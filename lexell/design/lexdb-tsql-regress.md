# LexDB against a PostgreSQL-derived SQL Server regression suite

What the TDS (SQL Server) door does on 67 core SQL tests translated from PostgreSQL 18.6's regression suite and validated against live SQL Server 2022, and what to fix, in order.

## The suite and how it was built and run

- **Source & translation:** 69 core SQL tests from PostgreSQL 18.6 `src/test/regress` (`test_setup` plus 68 non-PG-internal SQL tests covering types, expressions, DDL, constraints, joins, subqueries, aggregates, grouping sets, windows, CTEs, DML, `MERGE`, `OUTPUT`, transactions, identity, computed columns, views, foreign keys, temp tables, sequences, `ALTER TABLE`, and JSON). Translated to T-SQL by `lexell/tests/lexdb/tsql_regress/convert.py` (`::` casts, typed literals, scalar types, `LIMIT`/`OFFSET`, `#temp` tables, `COPY` → batched `INSERT`s, computed columns, `RETURNING` → `OUTPUT`, standard function name mappings).
- **Live SQL Server 2022 oracle:** Every translated script was executed against a fresh database (`lexdb_tsql_regress`) on SQL Server 2022 (`127.0.0.1:14330`, container `lxl-mssql`) via `lexell/tests/lexdb/tsql_regress/tsql_runner.lxl` (native `lib/sqlserver` client).
  - Raw conversion: 14,735 batches → 5,906 succeeded (`test_setup` 90/90 = 100%).
  - Filtering (`run.py --mode filter`): kept all batches that succeeded on SQL Server 2022 plus genuine T-SQL semantic/runtime error tests (overflow, divide-by-zero, cast failures, constraint violations, ambiguous columns, transaction errors, sequence bounds), dropping PG-only syntax/function/object noise (`102`, `156`, `195`, `207`, `208`, `2715`, `3701`, etc.).
  - Re-verified on a brand-new SQL Server 2022 database: **67 tests, 7,136 batches** (5,872 passing batches including 1,789 result-set queries, plus 1,264 semantic error tests; zero syntax errors).
  - Determinism self-check (SQL Server vs a second fresh SQL Server database): **7,136 / 7,136 (100%)** match once the database name in `information_schema.views`/`sequences` is normalized (`--target-db`).
- **LexDB run:** `lexell/compiler/out/lxlc lexell/cmd/lexdb.lxl --native -o <bin>` (`LXL_NOCACHE=1`), fresh data directory, TDS on `127.0.0.1:15433` under a restart-on-exit loop:
  ```
  python3 lexell/tests/lexdb/tsql_regress/run.py --mode target \
      --suite ~/Work/lexdb-bench/tsqlreg/validated \
      --oracle-dir ~/Work/lexdb-bench/tsqlreg/oracle_validated \
      --dsn "Server=127.0.0.1,15433;UID=sa;PWD=x;Encrypt=no" \
      --target-db lexdb --out ~/Work/lexdb-bench/tsqlreg/lexdb_run
  python3 lexell/tests/lexdb/tsql_regress/summarize.py ~/Work/lexdb-bench/tsqlreg/lexdb_run
  ```
- **Scoring:** Every batch is aligned 1-to-1 by batch number against SQL Server 2022's recorded output:
  - `match`: both succeed with identical columns/rows/counts, or both error with the same SQL Server error number.
  - `quiet_diff`: both succeed, but output differs (silent wrong answer, row-count difference, formatting/scale difference, or unordered tie difference).
  - `lexdb_error`: SQL Server succeeds, LexDB returns an error (or disconnects).
  - `missing_error`: SQL Server returns a semantic error, LexDB silently succeeds.
  - `err_code_diff`: both error, but with different SQL Server error numbers.
- **Raw results (outside git):** `~/Work/lexdb-bench/tsqlreg/` (`raw/`, `oracle_raw/`, `validated/`, `oracle_validated/`, `lexdb_run/`, `lexdb_server.log`).

## Result

### Baseline (commit `550d5f82`)

| outcome | tests | notes |
|---|---:|---|
| pass | 18 | `text`, `expressions`, `insert`, `create_table`, `create_index` (185), `create_procedure`, `create_function_sql`, `select` (35), `select_into`, `join_hash` (67), `returning` (29), `transactions` (255), `select_views`, `truncate` (76), `collate`, `sqljson`, `sqljson_queryfuncs`, `sqljson_jsontable` |
| fail | 45 | output or error status differs on ≥1 batch |
| crash | 4 | `char`, `date`, `timestamp`, `timestamptz` |
| timeout | 0 | — |

### Progress across passes (`lexdb_run` → `lexdb_run2` → `lexdb_run3` → `lexdb_run4`)

| metric | baseline | Tier 1 + 2 (`run2`) | Tier 3a (`run3`) | Tier 3b (`run4`) | total delta |
|---|---:|---:|---:|---:|---:|
| passing test files (of 67) | 18 | 24 | 26 | **26** | +8 (`+strings`, `+bit`, `+test_setup`, `+varchar`, `+case`, `+with`, `+limit`, ...) |
| crashing test files | 4 | 0 | 0 | **0** | −4 (0 panics / 0 restarts) |
| matching batches (of 7,136) | 5,826 (81.6%) | 6,234 (87.4%) | 6,458 (90.5%) | **6,505 (91.2%)** | +679 (+9.6 pp) |
| lexdb-only errors | 613 | 203 | 168 | **162** | −451 (−74%; 76 of 162 are read-only views) |
| quiet diffs | 354 | 381 | 275 | **236** | −118 (−33%) |
| missing errors | 139 | 124 | 69 | **67** | −72 (−52%) |
| `Msg 195` missing functions | 49 | 0 | 0 | **0** | −49 |
| `Msg 208` missing objects | 70 | 3 | 3 | **3** | −67 |
| `Msg 241` date/time parse errors | 65 | 11 | 1 | **1** | −64 |
| `Msg 8114` numeric parse errors | 37 | 8 | 8 | **2** | −35 |
| `Msg 156` syntax errors | 14 | 3 | 3 | **3** | −11 |

Notes from `run4`:
- `merge` quiet diffs dropped 20 → 3 after rejecting target-qualified refs in `WHEN NOT MATCHED` (`TS4104`).
- `money` errors dropped 6 → 0 and quiet diffs 20 → 9 after parsing `$`/`,` in `money`/`smallmoney`.
- `groupingsets` quiet diffs dropped 12 → 5 (the remaining 5 have no `ORDER BY`); `window`'s 24 `VAR`/`VARP`/`STDEV`/`STDEVP` diffs compute identical values to the 16th digit in reverse row order (no outer `ORDER BY`).
- The `join` ~13s outlier is a single query (batch 316: `tenk1 × tenk1` 3-way `OR` join, 100M candidate pairs).

| batch classification | count | share |
|---|---:|---:|
| match (identical output or same error number) | 5,826 | 81.6% |
| lexdb-only errors (incl. 151 post-crash skipped batches) | 613 | 8.6% |
| quiet diffs (both succeed, output differs) | 354 | 5.0% |
| error-code diffs (both error, different Msg number) | 204 | 2.9% |
| missing errors (SQL Server errors, LexDB accepts) | 139 | 1.9% |
| **total** | **7,136** | **100%** |

Many failures cascade from a small set of root causes (for example, 151 of the 613 LexDB-only errors are simply the unexecuted tail after the 4 crashes, ~70 quiet diffs across `int2`/`int4`/`int8`/`union` stem from empty-string integer coercion, and `test_setup`'s 2 trailing-space `CHAR`/`VARCHAR` failures cascade into `char`/`varchar`).

## P0: Server crashes and TDS wire corruption (4 tests)

Every panic in LexDB ends the server process and drops every connected client.

1. **`date` integer overflow panic at `lexdb_tds.lxl:517` (`date3`).**
   - Repro: `SELECT CAST('infinity' AS date), CAST('-infinity' AS date);` (`date` batch 175).
   - Cause: In TDS mode, LexDB still accepts PostgreSQL `'infinity'`/`'-infinity'` into `Val.Date` sentinel `i64` min/max values (SQL Server rejects them with Msg 241), and `date3()` computes `let d = days2000 + DAYS_0001_TO_2000`, trapping with `Lexell: integer overflow`.
2. **`timestamp` and `timestamptz` integer overflow panics at `lexdb_tds.lxl:741` and `lexdb_tds.lxl:755`.**
   - Repro: `INSERT INTO TIMESTAMP_TBL VALUES ('infinity'); SELECT d1 FROM TIMESTAMP_TBL;` (`timestamp` batch 88) and the `datetimeoffset` equivalent (`timestamptz` batch 109).
   - Cause: Same PG `'infinity'`/`'-infinity'` sentinel (`TS_INF`/`TS_NINF`) accepted on insert in TDS mode, then `us - days * DAY_US` overflows when encoding `Val.Ts` (`:741`) or `Val.Tsz` (`:755`).
   - Fix in two layers: (a) reject PG `'infinity'`/`'-infinity'` (and `'today'`/`'yesterday'`/`'tomorrow'`/`'epoch'`) in T-SQL date/time parsing with Msg 241, and (b) guard `date3()` and `Val.Ts`/`Val.Tstz`/`Val.Tsz` encoding in `lexdb_tds.lxl` with range checks before arithmetic so an out-of-range value can never panic the encoder.
3. **TDS wire framing corruption on bare `CHAR` (`char` batch 12).**
   - Repro: `CREATE TABLE #CHAR_TBL(f1 char); INSERT INTO #CHAR_TBL VALUES ('a'); SELECT c.* FROM #CHAR_TBL c WHERE c.f1 = 'a';`.
   - Client error: `tds: a value of column f1: 1 bytes for a size of 0` (connection broken / dropped).
   - Cause: Bare `CHAR` (which defaults to `CHAR(1)` in SQL Server) emits column metadata max length `0` on this query path while writing a 1-byte payload in the row, violating TDS framing.

## P1: Silent wrong answers & missing semantic errors

### A. String/type coercion & formatting differences (large quiet-diff sources)

1. **Trailing spaces on `CHAR(n)` / `VARCHAR(n)` (`test_setup` batches 2 & 14, `char`, `varchar`).**
   - `INSERT INTO CHAR_TBL (f1) VALUES ('abcd    ')` and `INSERT INTO VARCHAR_TBL (f1) VALUES ('abcd    ')` succeed in SQL Server (ANSI SQL trims trailing spaces to check length); LexDB rejects both with Msg 2628 (`value too long for type character varying(4)`), dropping the `CHAR_TBL` and `VARCHAR_TBL` fixture rows right in `test_setup`.
2. **Leading-dot numeric strings rejected (`numeric`, 37 LexDB-only Msg 8114 errors).**
   - `INSERT INTO num_exp_div VALUES (2, 7, '.41357483778485235518')` and `'-.00000012551512084352'` fail in LexDB (`Error converting data type varchar to numeric`). SQL Server accepts leading `.` / `-.` without a leading `0`.
3. **Empty/whitespace string → numeric/int/float coercion (`int2`, `int4`, `int8`, `float4`, `float8`, `union` — ~70 quiet diffs + 13 LexDB-only errors).**
   - SQL Server coerces `''` and `'   '` to `0` when inserting/casting to `smallint`, `int`, `bigint`, `real`, `float`; LexDB rejects them with Msg 245/8114, leaving `INT2_TBL`/`INT4_TBL`/`INT8_TBL` with 5 rows instead of 8 and cascading into every subsequent query on those tables.
4. **Date/time input formats (`date`, `time`, `timestamp`, `timestamptz` — 65 LexDB-only Msg 241 errors, 38 missing Msg 241 errors).**
   - LexDB rejects standard SQL Server date formats: `19990108`, `990108`, `1/8/1999`, `01/02/03`, `January 8, 1999`, `1999-Jan-08`, `08-Jan-1999`, `1999 Jan 08`.
   - Conversely, LexDB accepts PG-only strings (`'today'`, `'yesterday'`, `'tomorrow'`, `'infinity'`, `'-infinity'`) and `date - date` subtraction (8 missing Msg 8117 errors) that SQL Server rejects.
5. **`MONEY` division scale (`money`, 20 quiet diffs).**
   - `SELECT m / CAST('2' AS money)` returns `61.5000` (scale 4) in SQL Server vs `61.5000000000000000000` in LexDB; `m / 2` returns `61.5000` vs `61.500000`.
6. **`REVERSE(varbinary)` (`strings`, 9 quiet diffs).**
   - `SELECT reverse(CAST('\xaa' AS varbinary(max)))` returns `''` in LexDB vs `'aax\'` in SQL Server (SQL Server implicitly casts `varbinary` to `varchar` for `REVERSE`).

### B. Missing SQL Server error checks (139 batches)

1. **Integer/numeric arithmetic errors not raised:**
   - `CAST(-32768 AS smallint) % CAST(-1 AS smallint)` and `CAST(-2147483648 AS int) % CAST(-1 AS int)` (`int2`, `int4` — SQL Server raises Msg 8115 overflow).
   - `POWER(CAST('0' AS numeric), '-1')` (`numeric` b532 — SQL Server raises Msg 8134 divide-by-zero; also 2 cases in `int8`).
   - Numeric precision/scale overflow (`numeric` b668–682, 5 cases of Msg 8115).
   - `numeric ^ int` / `numeric ^ numeric` (29 cases of Msg 8117/402 — LexDB evaluates PG exponentiation `^` on `numeric`, whereas in T-SQL `^` is bitwise XOR on integers only).
2. **`UNIQUE` constraint NULL semantics (`constraints`, 4 cases of Msg 2627).**
   - SQL Server enforces at most one `NULL` per `UNIQUE` constraint/index; LexDB follows PostgreSQL and allows multiple `NULL`s.
3. **Ambiguous column name in `ORDER BY` (`join`, `select_implicit`, 5 cases of Msg 209).**
   - `SELECT * FROM J1_TBL LEFT JOIN J2_TBL ON J1_TBL.i = J2_TBL.i ORDER BY i` and `SELECT a, a FROM t ORDER BY a` fail with Msg 209 in SQL Server; LexDB picks one silently.
4. **Unmatched `COMMIT` / `ROLLBACK` (`numeric`, `timestamp`, `timestamptz`, `merge`, `subselect`, 10 cases of Msg 3902/3903).**
   - SQL Server raises Msg 3902/3903 when `COMMIT`/`ROLLBACK` runs with `@@TRANCOUNT = 0`; LexDB silently accepts it.

### C. Query & DDL behavioral differences

1. **`GROUPING SETS` on empty input (`groupingsets`, 12 quiet diffs).**
   - `SELECT a, b, sum(v), count(*) FROM #empty GROUP BY GROUPING SETS ((a,b), ())` returns **0 rows** in SQL Server, whereas LexDB follows PostgreSQL and returns 1 row (`NULL, NULL, NULL, 0`).
2. **`CREATE SEQUENCE` default `START WITH` (`constraints` b33, `sequence`).**
   - SQL Server's `CREATE SEQUENCE s` (without `START WITH`) defaults to the type's `MINVALUE` (`-9223372036854775808` for `bigint`); LexDB defaults to `1`.
3. **Computed columns & `MERGE` edge cases (`generated_virtual` 7 quiet diffs, `merge` 20 quiet diffs, `window` 18 quiet diffs).**
   - `window`: `last_value(four) OVER (ORDER BY ten)` and `ntile(3) OVER (ORDER BY ten, four)` show different tie ordering / default frame behaviour on `tenk1` (needs per-query check: part tie-order, part frame).
   - `merge`: an extra `(NULL, 40)` row appears in `target` (b104/108) where SQL Server did not insert it.

## P2: Missing T-SQL functions, syntax, and DDL features

1. **5 standard T-SQL built-in functions missing (`Msg 195`, 49 errors across 7 tests):**
   - `VAR` (14), `STDEV` (11), `VARP` (11), `STDEVP` (9), `RAND` (4). LexDB already implements the underlying PostgreSQL functions (`var_samp`/`var_pop`/`stddev_samp`/`stddev_pop`/`random`), so wiring the T-SQL names is cheap and high-value.
2. **Read-only views (`updatable_views`, `triggers`, `generated_*`, `create_view`, `alter_table`, `identity` — 76 errors + 45 quiet diffs):**
   - `INSERT` (33), `UPDATE` (22), `MERGE` (13), and `DELETE` (8) through simple views are rejected (`lexdb's views are read-only`).
3. **T-SQL parser gaps (`Msg 156`, 14 errors):**
   - `SELECT ... AS true` / `AS false` (6 errors in `boolean` — `true`/`false` are not reserved keywords in T-SQL).
   - `MERGE INTO t USING s1 INNER JOIN s2 ON ...` and `USING (...) FULL JOIN ...` (5 errors in `merge` — unparenthesized joined source in `MERGE ... USING`).
   - Nested parenthesized `LEFT JOIN` form (`join` b186–188, 3 errors).
4. **Foreign keys on `#temp` tables (`foreign_key`, `alter_table`, `with` — 15 direct errors + ~47 cascading `Msg 208` errors):**
   - SQL Server accepts (and ignores with a warning) `FOREIGN KEY` constraints declared on `#temp` tables; LexDB rejects `CREATE TABLE #t (... REFERENCES ...)` with `constraints on temporary tables may reference only temporary tables`, which cascades into missing `#department`, `#tasks`, `#fktable`, `#fktable2`, `#selfref`, `#defc`.
5. **Window functions combined with `ROLLUP`/`CUBE`/`GROUPING SETS` (`groupingsets`, 4 errors).**
   - Currently rejected with `lexdb: window functions with ROLLUP, CUBE or GROUPING SETS are not supported`.

## Performance outlier noted

- **`join` took 26.56s on LexDB vs 0.40s on SQL Server 2022** (66× slower on the same 317 batches; all other 66 tests finished in 0.00s–0.49s each). Worth profiling which join query in `validated/sql/join.sql` triggers a nested-loop blowup.

## Priority order

**Tier 1 — Safety & protocol correctness (do first)**
1. Fix the 3 TDS encoder integer-overflow crashes (`lexdb_tds.lxl:517`, `:741`, `:755`) and reject PG `'infinity'`/`'-infinity'` in T-SQL date/time parsing (clears 3 crashes + ~136 post-crash errors).
2. Fix the bare `CHAR` TDS column-metadata size-0 framing bug (`char` batch 12; clears the 4th crash + 15 post-crash errors).

**Tier 2 — High-impact cheap wins (big jump in match rate)**
3. Add the 5 missing T-SQL built-in aliases: `VAR`, `VARP`, `STDEV`, `STDEVP`, `RAND` (49 errors).
4. Trim trailing spaces before length check on `CHAR(n)` / `VARCHAR(n)` inserts (fixes `test_setup` 90/90 + `char`/`varchar`).
5. Accept leading-dot numeric strings (`'.413...'`, `'-.000...'`) in string-to-`numeric` conversion (37 errors).
6. Accept `true`/`false` as unquoted column aliases and joined table sources in `MERGE ... USING` (11 of 14 `Msg 156` errors).
7. Accept (and ignore, matching SQL Server) FK constraints on `#temp` tables (15 direct + ~47 cascading `Msg 208` errors across `foreign_key`, `with`, `alter_table`).
8. Accept standard SQL Server date string formats (`YYYYMMDD`, `YYMMDD`, `MM/DD/YYYY`, `Month DD, YYYY`, `DD-Mon-YYYY`) and reject PG-only date keywords (`'today'`, `'yesterday'`, `'tomorrow'`) in T-SQL mode (65 LexDB-only + 38 missing errors).

**Tier 3 — Correctness & SQL Server semantic parity**
9. `INT`/`FLOAT` coercion of `''` / `'   '` → `0` in T-SQL mode (~70 quiet diffs).
10. Missing arithmetic/transaction/scoping errors: `MIN_INT % -1` (8115), `POWER(0, -1)` (8134), `COMMIT`/`ROLLBACK` outside txn (3902/3903), ambiguous `ORDER BY` column (209), `UNIQUE` single-NULL rule (2627), disallow `^` on `numeric` (8117/402).
11. `MONEY` division scale (4 fractional digits), `GROUPING SETS` empty-table semantics, `MERGE` extra-NULL-row investigation, `window` `last_value` check, `REVERSE(varbinary)`.
12. Profile and fix the 26s `join` outlier.

**Tier 4 — Larger features**
13. Updatable simple views (`INSERT`/`UPDATE`/`DELETE`/`MERGE` through a view — 76 errors + 45 quiet diffs, shared with PG Tier 2 #13).
14. Window functions over `ROLLUP`/`CUBE`/`GROUPING SETS` (4 errors).
15. `CREATE SEQUENCE` default `START WITH` = `MINVALUE` in T-SQL mode (confirm whether desired vs existing tests).
