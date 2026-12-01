# LexDB against PostgreSQL's own regression suite

What the PostgreSQL door does with the upstream test suite, and what to fix, in order.

## The suite and how it was run

- Suite: PostgreSQL 18.6 `src/test/regress` (`sql/`, `expected/`, `data/`), 231 tests in `parallel_schedule`
  order, run one at a time against one shared `regression` database (so later tests see the objects earlier
  ones made). PostgreSQL's own groups run in parallel; serial is a deliberate simplification.
- Runner: `lexell/tests/lexdb/pg_regress/run.py`; grouping: `lexell/tests/lexdb/pg_regress/summarize.py`.
  Run: `python3 lexell/tests/lexdb/pg_regress/run.py --pg-src ~/Work/postgres --port 55501 --out <dir>`,
  then `summarize.py <dir>`. The lexdb server runs under a restart-on-exit loop, because a crash ends the
  process.
- Scoring: a test passes only when its output is identical to PostgreSQL's `expected/` file. That is strict: one
  differing line fails a file.
- Build: `lexell/compiler/out/lxlc lexell/cmd/lexdb.lxl -o <bin>` (`LXL_NOCACHE=1`), server on 127.0.0.1.
- Raw results (not in git): `~/Work/lexdb-bench/pgreg/suite/` (`results.tsv`, `errors.tsv`, `diffs/`) and
  `~/Work/lexdb-bench/pgreg/summary.md`.

## Result

| outcome | tests |
|---|---|
| pass | 3 (`md5`, `infinite_recurse`, `psql_crosstab`) |
| fail (output differs) | 218 |
| crash (lexdb ended during the test) | 10 |

The 218 failures are not all equal. Many are cascades: one missing table or type makes every later statement
that uses it fail. Ranking below is by how many distinct tests a cause touches, not by raw error count.

## P0: the server dies (any client can take every connection down)

Each item below was reproduced on its own unless marked otherwise. A panic kills the process, so one statement
drops every connection.

1. **int8 `gcd` of −2^63.** `gcd((-9223372036854775807-1)::int8, 1::int8)` panics: `integer overflow at
   lexdb_lib.lxl:1430`. Expected: SQLSTATE 22003 "bigint out of range" (the test expects that).
2. **Negating an interval of −2^63 µs.** `select -('-9223372036854775808 us'::interval)` ends the server
   (interval test). Expected: out-of-range error.
3. **Interval and timestamp range overflow.** `date_bin('200000000 days'::interval, …)` and
   `timestamptz '294276-12-31 23:59:59 UTC' + interval '9223372036854775807 microseconds'` both end the server
   (timestamp, timestamptz, horology tests). Expected: "timestamp out of range" / "interval out of range".
4. **`pg_size_pretty(−2^63)`** ends the server (dbsize test): `integer overflow at lexdb_newfn.lxl:427`.
5. **`bigint()` in jsonpath on `1e1000`.** `jsonb_path_query('1e1000', '$.bigint()')` ends the server
   (jsonb_jsonpath test): `conversion out of range at lexdb_json.lxl:1057`. Expected: an error.
6. **Deep nesting in JSON.** `select repeat('[', 10000)::jsonb` ends the server with "Lexell: stack overflow" (jsonb
   test). Depth 300 is handled; depth 1000 crashes. Expected: "stack depth limit exceeded" (SQLSTATE 54001), which
   PostgreSQL raises at `max_stack_depth`.
7. **Empty `ROW()`.** `select ROW() IS NULL` ends the server (rowtypes test): `index out of range at
   lexdb_parse.lxl:1444`. The parser panics where it should report a syntax error.
8. **`lock` test, `CREATE VIEW lock_view7 AS SELECT * from lock_view2;`** after a `ROLLBACK`. The server ended at
   this point during the run. **Not reproduced on its own yet.**

Pattern: integer and range arithmetic is unchecked in several places, and recursion and parsing have no
depth/shape guard. The fix is per site (checked arithmetic that raises SQLSTATE), plus a general decision on
whether a Lexell runtime trap should ever reach the client. Tests here cannot pass until these stop.

## P1: parser

Syntax errors are the largest class (190 tests touch one). The main sources:

1. **Typed literals** `type 'text'`: `int4 '2'`, `bool 'true'`, `text '…'`, `name '…'`. The most common failing
   tokens (`"2"`, `"0"`, `"true"`, `"t"`, `"false"`, `"f"`) come from these. Used in many type tests.
2. **Keywords as column labels:** `SELECT true AS true;`.
3. **`VARIADIC` arguments and `ARRAY[...]` as function arguments:** `concat(variadic array[1,2,3])`.
4. **`INHERITS (…)`** on `CREATE TABLE` (inheritance tests).
5. **`TABLE t` as a query:** `FROM (TABLE int2_tbl) AS s (a, b)`.
6. **`DO` blocks** (mvcc test). Anonymous PL blocks.
7. **`ALTER DATABASE … CONNECTION LIMIT`** and `REASSIGN OWNED` (database test).
8. Smaller, to confirm one by one: nested block comments (comments test: `syntax error at or near "embedded"`),
   `\if` in psql scripts (numa test: `unrecognized value ":skip_test"`).

## P2: DDL and commands (distinct tests affected, in brackets)

- **`ALTER TABLE` covers only** ADD, DROP, ALTER COLUMN, VALIDATE CONSTRAINT, RENAME and SET SCHEMA [49].
- **`CREATE TYPE` is enum-only** [42]; base, composite and range types are missing, as are the range functions.
- **`ALTER INDEX` is RENAME only** [15]; **`ALTER TYPE` is ADD VALUE only** [14]; `ALTER SCHEMA` only in part.
- **Not supported yet:** `CREATE DOMAIN` [32], `CREATE OPERATOR` [25], `CREATE RULE` [18], `CREATE AGGREGATE` [9],
  `CREATE POLICY` [9], `CREATE CAST` [8], `CREATE STATISTICS` [9], `CREATE FOREIGN …` [9], `CREATE COLLATION`
  (collate tests), `EXCLUDE` constraints [9], `WITH (…)` view options [9], `time with time zone` [9].
- **Index access methods other than btree:** GiST, GIN, hash, SP-GiST, BRIN [27].
- **Views are read-only:** INSERT [11], UPDATE [5] and MERGE [2] through a view are refused. Updatable views are
  missing.
- **Arrays of enum types** [14].
- **`COPY FROM` a server-side file** [15]: lexdb reads only STDIN. The regression suite uses files, so this will
  stay red unless the suite is adapted. It is a decision, not a bug.
- **Privileges and roles:** `role "…" does not exist` [12], column privileges [8], row-level security and policies.
- **Savepoints:** `savepoint "…" does not exist` [12]. Check whether this is a cascade from an earlier
  error or a real gap.
- **GUCs:** `unrecognized configuration parameter` [9].

## P3: functions and types

- **`LANGUAGE plpgsql` only for trigger functions** [58]. Largest semantic gap after the parser. Functions that
  return a value are refused.
- **Languages:** `internal` [13] and `c` [14] are not present. `c` needs the regression module `regress.so`
  and is out of scope. `internal` is the built-in function set and needs a decision.
- **Input validation functions:** `pg_input_is_valid` [45] and `pg_input_error_info` [46]. Many type tests call them.
- **Set-returning functions in select lists and SQL-function bodies:** `generate_series(1, a)` and
  `select max(…), generate_series(1,3) …` fail [18]. Plain `FROM generate_series(1,3)` works, so the gap is the
  position, not the function.
- **Full text search is absent:** `to_tsvector`, `to_tsquery`, `ts_lexize`, `websearch_to_tsquery`, used by the
  tsearch, tsdicts, tstypes and json tests (about 300 errors in total).
- **JSON:** `json_populate_record` [80 errors]; the `jsonpath` type is missing [3 tests].
- **Geometric types** (`point`, `path`, `box`, `line`, `circle`, `lseg`…): missing; these break `test_setup`
  itself (`point_tbl`) and so cascade.
- **Range and multirange types:** `numrange`, `int4range` and their functions [rangetypes, multirangetypes].
- **Date and time input:** `date`, `timestamp` and `timestamptz` reject PostgreSQL's accepted formats: textual
  months (`January 8, 1999`, `Jan-08-1999`), `BC`, Julian day (`J2451187`) [date 2, timestamp 5, timestamptz 3 tests].
- **Integer literal forms:** hex, octal and binary with `_` separators, e.g. `0x42F`, `0o273`, `0b100101`,
  `1_000_000` [int4, int8 tests].
- **Miscellaneous:** `getdatabaseencoding` [9], `pg_numa_available` [numa], `pg_database` relation [database],
  `tg_backlink_set` [plpgsql], `check_estimated_rows` [stats, 382 errors].

## P4: wrong behaviour (not missing features)

- **Table-alias scoping in DELETE and UPDATE.** `DELETE FROM delete_test dt WHERE delete_test.a > 25` must fail
  with `invalid reference to FROM-clause entry … HINT: Perhaps you meant to reference the table alias "dt"`.
  lexdb reports `missing FROM-clause entry`. The error is right; the message and hint differ.

- **Set-returning functions in the select list give wrong answers without an error.** `select
  jsonb_path_query('[1,2]', '$[*]')` returns one blank (NULL) row; PostgreSQL returns 1 and 2. The same call in
  `FROM` (`select * from jsonb_path_query(…)`) is correct. `select unnest(array[7,8,9])` is correct, but
  `select generate_series(1,3)` errors, though `FROM generate_series(1,3)` works. The select-list path is
  inconsistent between functions.

The runner counts only lexdb-only ERROR lines, so these silent wrong results are not in the counts. Probing
found this one by hand. A systematic count (PostgreSQL's expected rows against lexdb's rows, where no error
is printed) is still to do.

## Function coverage

Measured against PostgreSQL 18.6's `doc/src/sgml/func.sgml` (1,164 documented function names) and a list of
174 commonly used functions written for this check.

- **Regression suite calls:** 560 of the 1,164 documented names appear in the suite's SQL. 168 of the 174
  common functions appear. A name in the SQL does not mean its behaviour is checked, so this is name coverage.
- **lexdb source mentions:** 378 of the 1,164 documented names appear as strings in `lexell/cmd/lexdb*.lxl`
  (a heuristic: a name can appear without being dispatched). 164 of the 174 common functions do.
- **Common functions the suite calls that lexdb does not mention:** `corr`, `regr_slope`, `sha256`,
  `convert_from`, `convert_to`, `justify_days`, `justify_hours`, `json_populate_record`, `jsonb_to_record`,
  `jsonb_to_recordset`.
- **Spot checks of the common list on lexdb:** `stddev`, `percentile_cont`, `width_bucket`,
  `regexp_split_to_array`, `to_char`, `to_number`, `date_trunc`, `make_interval`, `json_object_agg`,
  `jsonb_set`, `overlay`, `translate`, `to_timestamp`, `md5`, `lag`, `nth_value`, `string_agg … order by`,
  `array_position`, `unnest`, `gcd`, `ntile`, `gen_random_uuid`, `current_schema` all match PostgreSQL.
  Failing: `mode() WITHIN GROUP` (syntax error), `sha256`, `convert_to`, `corr`, and the select-list
  set-returning cases above.
- Lists and per-name status: `~/Work/lexdb-bench/pgreg/doc_functions.txt`, `doc_fn_status.tsv`,
  `common_fns.txt`, `common_status.tsv`.

## Decisions rather than bugs

- Tablespaces (lexdb has none). Logical replication and publications. C-language functions (`regress.so`).
  Server-side `COPY FROM` file.

## Harness caveats

- The first run was invalid: the server died mid-run and most later tests recorded "connection refused". The
  runner now runs one test at a time, checks the server after each test and waits for a restart.
- A panicking lexdb exits with status 0, so an exit-code check would miss crashes. The runner detects them from
  the output and from the server answering.
- `infinite_recurse` passes, so recursion limits do work for plpgsql. The JSON nesting path does not.

## Suggested order

1. P0 crashes: checked arithmetic at the eight sites above, a depth guard for JSON and the parser, and the empty
   `ROW()` panic. Each is small; together they stop the suite from losing connections.
2. Typed literals and the other parser forms (P1). They unblock most type tests.
3. `pg_input_is_valid`, `pg_input_error_info`, and the date and time input formats: cheap, and used throughout.
4. plpgsql functions that return values (P3), then DDL (P2), starting with `ALTER TABLE` coverage and domains.
5. Re-run and add the value-mismatch count before choosing among the remaining items.
