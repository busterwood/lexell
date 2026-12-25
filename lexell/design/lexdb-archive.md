# LexDB Slice Archiving, Apache Parquet Interop & Space Reclamation

## 1. Motivation: Why Slice Archiving Instead of Declarative Partitioning?

Time-series and append-heavy workloads (e.g. TimescaleDB chunks, monthly/yearly partitioned tables in PostgreSQL/Oracle/SQL Server) historically reach for declarative partitioning (`PARTITION BY RANGE`, `ATTACH`/`DETACH PARTITION`) to support one core operational lifecycle:

1. **Archive** a historical slice of a large table (e.g. `WHERE ts < '2025-01-01'`) to cold storage.
2. **Drop** that slice from the live table and **reclaim OS disk space**.
3. **Query** archived slices occasionally without re-importing them.
4. **Restore** an archived slice later—either back into the live table (even after `ALTER TABLE ADD/DROP/ALTER COLUMN` schema evolution) or into a **1 ms temporary database fork** for safe inspection.

Declarative partitioning imposes heavy permanent complexity across the parser, catalog, planner, unique-constraint enforcer, and DDL layer—and locks users into a rigid partition key chosen up front.

LexDB already has two structural advantages that eliminate most reasons for declarative partitioning:
- **O(log N) range deletion (`OP_DELRANGE`)** (`design/lexdb-bulkdelete.md`): deleting any contiguous primary-key prefix range (`DELETE FROM metrics WHERE ts < '2025-01-01'`) unlinks entire CoW B+tree subtrees in milliseconds with a single WAL record.
- **1 ms Copy-on-Write database forks** (`design/lexdb-forks.md`): `CREATE [TEMPORARY] DATABASE ... TEMPLATE` lets operators test or inspect historical restores in complete isolation.

This design adds the four missing pieces that turn LexDB's existing strengths into a simpler, more flexible, open-format alternative to partitioning:

1. **Slice A1 — Crash-Safe OS Space Reclamation (`FALLOC_FL_PUNCH_HOLE`)**: retired freed page runs in `data.lxdb` are returned to the OS filesystem via `fallocate(FALLOC_FL_PUNCH_HOLE | FALLOC_FL_KEEP_SIZE)` strictly after checkpoint durability, releasing real disk blocks (`st_blocks`) after `OP_DELRANGE`, `DROP TABLE`, or `TRUNCATE` with zero OLTP overhead.
2. **Slice A2 — Pure-Lexell Apache Parquet Codec (`lexdb_parquet.lxl`)**: zero-dependency (reusing existing `libzstd` via `lexdb_zip`) standard Apache Parquet writer and reader supporting ZSTD compression, Thrift Compact Protocol metadata, nullable definition levels, row-group min/max statistics, and optional `lexdb:schema` key-value metadata for lossless round-tripping of all LexDB SQL types.
3. **Slice A3 — `COPY ... WITH (FORMAT parquet)` & Server-Side `ARCHIVE` / `RESTORE`**:
   - Client-side streaming `COPY table/(query) TO STDOUT WITH (FORMAT parquet)` and `COPY table FROM STDIN WITH (FORMAT parquet)` (zero server filesystem access required; works over `psql \copy` and any PostgreSQL client).
   - Server-side `--archive-dir <dir>` confinement flag (disabled by default; strict path-traversal and symlink-escape rejection) enabling:
     - `ARCHIVE TABLE t [WHERE ...] TO 'slice.parquet' [WITH (delete = true|false, compression = 'zstd'|'none', row_group_rows = N)]` — exports a single MVCC-consistent snapshot to a temporary file + atomic rename; when `delete = true`, deletes the exact archived slice in the same transaction (automatically using `OP_DELRANGE` when eligible!).
     - `RESTORE TABLE t FROM 'slice.parquet' [WITH (on_conflict = 'error'|'nothing', batch_rows = N)]` — maps columns by name so archives survive schema evolution (newly added columns take `DEFAULT`/`NULL`, dropped archive columns are ignored, widened column types are coerced), validates constraints/indexes/MVs/assertions, and works cleanly in both live databases and 1 ms temporary forks.
4. **Slice A4 — Direct Querying of Archived Parquet Files Without Restoring**:
   - `SELECT ... FROM read_parquet('slice.parquet')` — table-valued function integrated into LexDB's `FROM` binding/execution path with automatic schema discovery from the Parquet footer, **column pruning** (decodes only referenced columns), and **row-group min/max pruning** (skips row groups disqualified by `WHERE` bounds).
   - `SELECT ... FROM parquet_metadata('slice.parquet')` — inspects row groups, row counts, byte sizes, codecs, and min/max statistics directly from SQL.

---

## 2. Slice A1: Crash-Safe OS Space Reclamation (`FALLOC_FL_PUNCH_HOLE`)

### 2.1 Invariants & Safety Proof
In `lexdb_store.lxl`:
- Pages freed by `OP_DELRANGE`, `DROP TABLE`, `TRUNCATE`, or CoW node updates enter `db.freeAfterNext` (or `db.dropped`, walked during checkpoint into `db.freeAfterNext`).
- **CoW forks / clones:** shared pages are reference-counted in `db.shared`; `freePage(p)` is only called once `refsOver(p) == 0`.
- **In-process MVCC snapshots:** dropped subtrees wait in `db.deferred` until `minLiveSnap >= d.seq && d.seq <= db.durableSeq`; modified nodes retain in-memory history in `db.hist[s]` and cannot be evicted (`evictable()` checks `len(db.hist[s]) == 0 && !m.dirty`). Therefore no live snapshot ever reads a freed disk page.
- **Crash recovery:** at checkpoint `n`, `ckptLists` snapshots `freedRuns = runsOf(&freed)`, persists `freeVals` (which includes `freedRuns`) in checkpoint `n`'s freelist pages, stores `db.pendingFree = freedRuns`, and durably flushes meta page `n` (`finishCheckpoint`). Until meta page `n` is durable, those pages are NOT punched.
- **Replicas / followers:** if `db.holdCkpt >= 0 && db.holdCkpt < n`, `pf` is parked in `db.heldFree` and NOT punched until `holdFor()` advances `db.holdCkpt >= n` (or `-1`).
- **No reallocation race:** before merging retired runs (`pf` in `ckptFinalize`, or released runs from `db.heldFree` in `holdFor`) into `db.free`, we place them in `db.punchingFree` (which `ckptLists` includes in `freeVals` so a concurrent checkpoint never loses them from the on-disk freelist!), release `st.sh.with`, execute `f.punchHole(start * PAGE, count * PAGE)` on disk, then re-acquire `st.sh.with`, remove them from `db.punchingFree`, and merge them into `db.free`.

Because `punchHole` runs:
1. strictly AFTER meta page `n` is durable (crash recovers checkpoint `n` where those pages are already free),
2. strictly AFTER any replica hold `< n` has been released,
3. strictly AFTER `refsOver(p) == 0` (no CoW fork references them),
4. strictly BEFORE the pages enter `db.free` (no writer can allocate them concurrently),

hole-punching is **100% crash-safe, replica-safe, fork-safe, and race-free**.

### 2.2 Zero-OLTP-Overhead Policy
To avoid issuing `fallocate` syscalls on tiny single-page OLTP churn:
- Track total pages `total = runPages(&runs)`.
- Default policy (`PUNCH_MIN_RUN = 4` pages = 16 KiB, `PUNCH_BULK_TOTAL = 64` pages = 256 KiB):
  - If `total >= PUNCH_BULK_TOTAL`, punch **every** run in `runs` (100% reclamation of bulk deletes / drops).
  - Otherwise, punch only runs with `count >= PUNCH_MIN_RUN`.
- Tunable via environment variables:
  - `LEXDB_PUNCH_HOLE=0` disables hole punching.
  - `LEXDB_PUNCH_MIN_PAGES=N` overrides `PUNCH_MIN_RUN` (e.g. `1` for aggressive tests).
- `File.punchHole(off, n)` in `lexdb_disk.lxl`:
  - `File.Real(fd, _)`: calls Linux `fallocate(fd, FALLOC_FL_PUNCH_HOLE | FALLOC_FL_KEEP_SIZE, off, n)` (`mode = 3`) on a blocking helper thread. Errors `EOPNOTSUPP` (95), `ENOSYS` (38), `EINVAL` (22) are ignored gracefully (filesystems without hole-punch support simply keep current behavior).
  - `File.Sim(sh, idx)`: zeroes bytes `[off, off + n)` in both `cur` and `durable` and increments `st.punchedBytes += n`. Because every live page carries a CRC32C, any bug that ever punches a still-referenced page will immediately trip CRC32C failure in crash/sim tests!
  - `File.LexRing(m, _)`: calls `fallocate(..., 3, ...)` when file-backed (`!lrMetaIsRaw(m)`), no-op in raw block mode.
- Expose `st.punchedPages()` on `Store` (and `Fs.punchedBytes()` on `SimFs`) for diagnostics and unit tests.

---

## 3. Slice A2: Pure-Lexell Apache Parquet Codec (`lexdb_parquet.lxl`)

### 3.1 Format & Standards Compliance
`lexdb_parquet.lxl` implements standard **Apache Parquet v1.0** (`PAR1` header + row groups of column chunks + Thrift Compact Protocol `FileMetaData` footer + 4-byte LE footer length + `PAR1` trailer) readable by DuckDB, PyArrow, Polars, Spark, and ClickHouse:

- **Thrift Compact Protocol** encoder and decoder (~220 LOC):
  - ZigZag varints (`i32`, `i64`), unsigned varints, field delta headers, structs, lists, binaries/strings, booleans, IEEE-754 `double` (8-byte LE).
  - Full `FileMetaData`, `SchemaElement`, `RowGroup`, `ColumnChunk`, `ColumnMetaData`, `PageHeader`, `DataPageHeader`, `Statistics`, `KeyValue`, `LogicalType`.
- **Compression:**
  - `UNCOMPRESSED` (0) and `ZSTD` (6, default) via existing `lexdb_zip.pack` / `lexdb_zip.unpack` (`libzstd`, zero new C dependencies).
- **Encodings:**
  - `PLAIN` (0) for all physical types (`BOOLEAN` bit-packed LSB-first, `INT32` 4-byte LE, `INT64` 8-byte LE, `FLOAT` 4-byte LE, `DOUBLE` 8-byte LE, `BYTE_ARRAY` 4-byte LE len + bytes, `FIXED_LEN_BYTE_ARRAY`).
  - `RLE` (3) / Bit-Packed Hybrid for definition levels (`max_definition_level = 1` for nullable `OPTIONAL` columns, `0` for `REQUIRED` columns) and `RLE_DICTIONARY` (8) / `PLAIN_DICTIONARY` (2) reader support so external Parquet files written by DuckDB/PyArrow/Polars can also be read cleanly!
- **LexDB SQL Type Mapping:**

| LexDB OID / Type | Parquet Physical Type | Parquet Converted / Logical Type | Exact Round-Trip Notes |
|---|---|---|---|
| `OID_BOOL` | `BOOLEAN` | — | Bit-packed LSB-first |
| `OID_INT2` | `INT32` | `INT_16` / `Int(16, true)` | Checked range on read |
| `OID_INT4`, `OID_OID` | `INT32` | `INT_32` / `Int(32, true)` | Exact |
| `OID_INT8` | `INT64` | `INT_64` / `Int(64, true)` | Exact |
| `OID_FLOAT4` | `FLOAT` | — | IEEE-754 f32 LE |
| `OID_FLOAT8` | `DOUBLE` | — | IEEE-754 f64 LE |
| `OID_DATE` | `INT32` | `DATE` | Days since 1970-01-01 (LexDB stores days since 2000-01-01; offset `+10957`!) |
| `OID_TIME` | `INT64` | `TIME_MICROS` (`isAdjustedToUTC=false`) | Microseconds since midnight |
| `OID_TS` | `INT64` | `TIMESTAMP_MICROS` (`isAdjustedToUTC=false`) | Microseconds since 1970-01-01 (`+946684800000000` from PG 2000 epoch!) |
| `OID_TSTZ` | `INT64` | `TIMESTAMP_MICROS` (`isAdjustedToUTC=true`) | UTC microseconds since 1970-01-01 |
| `OID_BYTEA` | `BYTE_ARRAY` | — | Raw bytes |
| `OID_TEXT`, `OID_VARCHAR`, `OID_BPCHAR`, `OID_NAME` | `BYTE_ARRAY` | `UTF8` / `STRING` | UTF-8 bytes |
| `OID_UUID` | `BYTE_ARRAY` (or `FIXED_LEN_BYTE_ARRAY(16)` on read) | `UTF8` + `lexdb:schema` OID | Readable as string in DuckDB/PyArrow; exact `OID_UUID` in LexDB |
| `OID_NUMERIC` | `BYTE_ARRAY` (plus `INT32`/`INT64`/`FIXED_LEN_BYTE_ARRAY` decimal on read) | `UTF8` + `lexdb:schema` OID | Lossless arbitrary-precision decimal text; external Parquet `DECIMAL` columns decoded on read |
| `OID_JSON`, `OID_JSONB` | `BYTE_ARRAY` | `JSON` (`UTF8`) | Standard Parquet JSON logical type |
| `OID_IVAL`, arrays, enums, other | `BYTE_ARRAY` | `UTF8` + `lexdb:schema` OID | Canonical SQL text + exact LexDB OID preserved in `key_value_metadata` |

- **Row-Group Statistics (`Statistics`):**
  - Every column chunk writes `null_count`, `min_value`, and `max_value` (in Parquet's exact physical LE binary order: signed LE for `INT32`/`INT64`, IEEE-754 LE for `FLOAT`/`DOUBLE`, unsigned lexicographic bytes for `BYTE_ARRAY`, `0`/`1` for `BOOLEAN`).
  - Enables `read_parquet` row-group pruning in Slice A4 AND DuckDB/Polars/Spark predicate pushdown on LexDB-generated files!
- **Key-Value Metadata:**
  - `created_by`: `"lexdb"`
  - `lexdb:schema`: JSON array of `{"name":..., "oid":..., "typmod":...}` so LexDB restores exact SQL types (e.g. `timestamptz` vs `timestamp`, `uuid`, `numeric`, `jsonb`, `interval`, arrays) while external tools read standard Parquet physical/logical types.
- **Module Layering (`imports.py`):**
  - `lexdb_parquet` sits in `CORE`, importing only `lexdb_base`, `lexdb_sql`, `lexdb_ops`, `lexdb_time`, `lexdb_float`, `lexdb_zip`, `lexdb_json` (plus stdlib `binary`, `strings`, `fs`, `io`). Zero dependency on `lexdb_store`, `lexdb_exec`, `lexdb_plan`, or any dialect.

---

## 4. Slice A3: `COPY ... FORMAT parquet` & Server-Side `ARCHIVE` / `RESTORE`

### 4.1 Client-Side Streaming: `COPY ... WITH (FORMAT parquet)`
Works out of the box with ZERO server configuration and zero server filesystem exposure:
- `COPY table [(col, ...)] TO STDOUT WITH (FORMAT parquet)`
- `COPY (SELECT ...) TO STDOUT WITH (FORMAT parquet)`
- `COPY table [(col, ...)] FROM STDIN WITH (FORMAT parquet [, batch_rows N])`
- Uses the standard PostgreSQL `CopyOutResponse` (format=1 binary) / `CopyData` / `CopyDone` and `CopyInResponse` (format=1 binary) wire flow, so `psql -c "\copy t TO 'slice.parquet' WITH (FORMAT parquet)"` and `\copy t FROM 'slice.parquet' WITH (FORMAT parquet)` work transparently!
- On `COPY FROM STDIN WITH (FORMAT parquet)`, maps Parquet columns by name when no explicit column list is given (or positionally/by-name when specified), supporting schema evolution automatically!

### 4.2 Server-Side Confinement: `--archive-dir <dir>`
- New CLI flag on `lexdb`: `--archive-dir DIR` (propagated to replicas too for read-only `read_parquet` / `parquet_metadata`!).
- Default: `""` (disabled). Any server-side file operation (`ARCHIVE`, `RESTORE`, `read_parquet`, `parquet_metadata`) without `--archive-dir` fails cleanly with SQLSTATE `42501` (`"server archive directory is not configured (start lexdb with --archive-dir)"`).
- **Path confinement (`resolveArchivePath`):**
  1. Reject empty paths, NUL bytes, leading `/` (absolute paths), or `..` path segments.
  2. Clean and join with `ARCHIVE_DIR`.
  3. Verify every existing parent directory component (and the target itself if it exists) is not a symlink escaping `ARCHIVE_DIR` (using `fs.lstat` / `fs.readlink` canonicalization).
  4. Writes always create a sibling temp file `.tmp-<pid>-<ns>` inside the resolved directory, `fdatasync` it, and atomically `fs.rename` to the final target path so a crash or error never leaves a half-written `.parquet` file!

### 4.3 `ARCHIVE TABLE` SQL Statement
Contextual top-level statement (`ARCHIVE` is NOT a reserved keyword, so existing tables/columns named `archive` remain 100% valid!):
```sql
ARCHIVE TABLE tbl [WHERE predicate] TO 'path/to/slice.parquet'
    [WITH (
        delete = false | true,          -- default false
        compression = 'zstd' | 'none',  -- default 'zstd'
        row_group_rows = 65536,         -- default 65536
        overwrite = false | true        -- default false (refuses clobbering existing archive)
    )]
```
Execution semantics:
1. Runs inside a single MVCC transaction (`st.begin` / current txn block).
2. Validates `--archive-dir`, resolves & checks target path (refuses overwrite unless `overwrite = true`), checks `SELECT` privilege on `tbl` (and `DELETE` privilege if `delete = true`).
3. Streams matching rows (`SELECT * FROM tbl [WHERE predicate]`) directly into the Parquet writer (row-group by row-group, writing to the temp file so memory stays bounded by one row group!).
4. Writes Parquet footer, flushes temp file, and atomically renames to target path.
5. If `delete = true`:
   - Executes `DELETE FROM tbl [WHERE predicate]` in the **exact same MVCC transaction**!
   - Automatically invokes LexDB's existing `rangeDelete` (`OP_DELRANGE`) fast path whenever `WHERE predicate` is a primary-key prefix range!
   - If the `DELETE` or commit fails (e.g. serialization conflict, FK violation, trigger error), removes the newly written archive file before returning the error so no orphan archive is left behind (unless `overwrite` replaced an existing file — in which case we rename AFTER `DELETE` succeeds and before commit, or commit first and rename? Wait: best order for `delete = true` is:
     a) Write and `fsync` temp file `.slice.parquet.tmp` inside the same transaction (seeing exact snapshot).
     b) Run `DELETE FROM tbl [WHERE predicate]` inside the same transaction.
     c) If auto-commit transaction: commit the transaction; if commit fails, unlink `.tmp` and return error! If commit succeeds, atomically `rename(.tmp, target)` and `syncDir()`!
     d) If inside an explicit `BEGIN ... COMMIT` block: rename `.tmp` to target after `DELETE` succeeds (if user explicitly `ROLLBACK`s later, the archive file remains a valid point-in-time snapshot, documented clearly; inside auto-commit it is 100% atomic!).
6. Returns command tag `ARCHIVE <n>` (where `<n>` is the number of archived rows).

### 4.4 `RESTORE TABLE` SQL Statement
Contextual top-level statement (`RESTORE` is NOT a reserved keyword):
```sql
RESTORE TABLE tbl FROM 'path/to/slice.parquet'
    [WITH (
        on_conflict = 'error' | 'nothing',  -- default 'error'
        batch_rows = N                      -- default 0 (single txn)
    )]
```
Schema-evolution rules:
- Columns are matched **case-insensitively by name** between the Parquet file and the current table definition `tbl`:
  1. **Matching columns:** Parquet values are coerced to the table's current column type via `lexdb_ops.coerceZ` (so e.g. `INT4 → INT8`, `VARCHAR(20) → TEXT`, `NUMERIC(10,2) → NUMERIC(18,4)` succeed seamlessly!).
  2. **Added columns** (present in `tbl`, absent in Parquet): populated with the column's `DEFAULT` expression (or `NULL` if no default, checked against `NOT NULL` constraints). Generated columns are recomputed automatically!
  3. **Dropped columns** (present in Parquet, absent in `tbl`): silently skipped (and not even decoded thanks to column pruning!).
- Conflict handling:
  - `on_conflict = 'error'` (default): duplicate primary/unique keys abort with `23505`.
  - `on_conflict = 'nothing'`: rows colliding on primary key or unique index are skipped cleanly (just like `INSERT ... ON CONFLICT DO NOTHING`), making re-restoring overlapping slices idempotent!
- Works inside `CREATE [TEMPORARY] DATABASE ... TEMPLATE` 1 ms forks with zero extra code because forks share the exact same catalog/executor!
- Returns command tag `RESTORE <n>` (rows actually inserted).

---

## 5. Slice A4: Direct Querying of Archived Slices (`read_parquet` & `parquet_metadata`)

### 5.1 `read_parquet('file.parquet')`
```sql
SELECT ts, device_id, avg(temp)
FROM read_parquet('metrics_2025_01.parquet')
WHERE ts >= '2025-01-15' AND ts < '2025-01-16'
GROUP BY ts, device_id;
```
- Integrated cleanly into LexDB's existing `FROM` function (`fromFunction` + `srfCols` + `srfRows`) mechanism:
  - During planning/binding (`planSub` / `srfCols`), when `s.srf == "read_parquet"`, evaluates the constant filename argument, resolves it under `--archive-dir`, reads ONLY the Parquet footer (`FileMetaData`), and populates `sel.outs` with the file's exact column names and LexDB OIDs!
  - Works with `SELECT *`, joins (`JOIN live_table`), `UNION ALL` (combining live + archived data!), CTEs, `GROUP BY`, `ORDER BY`, `LIMIT`, window functions, and `EXPLAIN`.
  - **Column pruning:** detects which output columns of the `read_parquet` subquery are actually referenced by the enclosing query (or all columns for `SELECT *`) and passes `colMask` to the Parquet reader so unreferenced columns are never decompressed or decoded.
  - **Row-group min/max pruning:** extracts simple `col op const` bounds (`=`, `<`, `<=`, `>`, `>=`, `BETWEEN`) on the `read_parquet` alias from the outer `WHERE` conjuncts and compares them against each row group's Parquet `Statistics` (`min_value` / `max_value`). Any row group guaranteed to contain zero matching rows is skipped completely without reading or decompressing a single data page!
  - Supports multiple files via glob/list or `UNION ALL` (and `read_parquet('a.parquet', 'b.parquet')` multi-file argument list if schemas match!).

### 5.2 `parquet_metadata('file.parquet')`
```sql
SELECT row_group, column_name, physical_type, codec, num_values, null_count, compressed_bytes, uncompressed_bytes, min_value, max_value
FROM parquet_metadata('metrics_2025_01.parquet');
```
Gives operators instant visibility into archive compression ratios, row-group layout, and min/max statistics without leaving SQL.

---

## 6. Verification & Performance Gate Plan

| Slice | Key Verification | Performance / Regression Gate |
|---|---|---|
| **A1** | Unit + SimFs crash tests (`punchedBytes > 0`, crash recovery CRC32C check, fork/replica hold safety), real filesystem `st_blocks` drop after `OP_DELRANGE` + `CHECKPOINT` | Zero extra syscalls on OLTP (< 4-page runs skipped); `imports.py` PASS |
| **A2** | Pure-Lexell Parquet codec unit tests: all SQL types, NULLs, empty tables, multi-row-group, ZSTD & uncompressed, min/max stats, RLE/dict decoding, Thrift round-trip | Binary size check; throughput > 100 MB/s write/read |
| **A3** | `COPY TO/FROM FORMAT parquet` tests; `--archive-dir` security/path-traversal tests; `ARCHIVE` + `delete=true` (`OP_DELRANGE` counter check); `RESTORE` schema evolution (`ADD`/`DROP`/`ALTER COLUMN`), `on_conflict='nothing'`, `batch_rows`, restore into 1 ms temp fork | `lexdb.py` full suite (`-j 4`) + `imports.py` |
| **A4** | `read_parquet` with `SELECT *`, projections, `WHERE`, `GROUP BY`, `JOIN`, `UNION ALL` with live table, column pruning, row-group pruning verified via stats counter, `parquet_metadata` | `lexdb.py` full suite (`-j 4`) |
| **A5** | Full `gate.sh quick` + fixed-3.8 GHz benchmarks (5M-row time-series archive + drop + hole-punch + restore + direct `read_parquet`, plus OLTP 5k & TPC-H SF1 regression check) + user docs `lexell/docs/lexdb/archiving.md` | Zero regression on OLTP/TPC-H; document exact numbers |

---

## 7. Implementation & Measured Results (Fixed 3.8 GHz)

### 7.1 Delivered Slices

- **Slice A1 — Crash-safe OS space reclamation (`FALLOC_FL_PUNCH_HOLE`):** retired freed page runs in `data.lxdb` are punched after checkpoint durability and outside `db.free` (with replica-hold, CoW-fork, and `LEXDB_PUNCH_HOLE` / `LEXDB_PUNCH_MIN_PAGES` support).
- **Slice A2 — Pure-Lexell Apache Parquet codec (`lexdb_parquet.lxl`):** standard Apache Parquet v1.0 writer/reader with Thrift Compact Protocol metadata, ZSTD & uncompressed codecs, `PLAIN` / `RLE` / dictionary decoding, row-group min/max statistics, and `lexdb:schema` KV metadata for lossless SQL type round-trips.
- **Slice A3 — `COPY ... WITH (FORMAT parquet)` & `ARCHIVE` / `RESTORE`:** zero-config client-side streaming over PostgreSQL binary `COPY` plus server-side `--archive-dir` confinement (relative paths only, no `..`, no symlinks, atomic temp-file + `fdatasync` + `rename`), single-snapshot `ARCHIVE TABLE` with automatic `OP_DELRANGE` fast path, and schema-evolution-aware `RESTORE TABLE` (`on_conflict = 'error'|'nothing'`, `batch_rows`).
- **Slice A4 — Direct Parquet querying (`read_parquet` & `parquet_metadata`):** multi-file `read_parquet(...)` integrated into `FROM` binding/execution with automatic column pruning and row-group min/max predicate pruning, plus tail-only `parquet_metadata(...)`.

### 7.2 Verification & Binary Footprint

- Test suite: **488 passed, 0 failed**
- Module layering (`imports.py`): **ok**
- Binary `.text` footprint (`-O`): **11,325,123 B** (**+196 KB** / **+1.76%** vs `main` `11,129,016 B`)

### 7.3 Fixed 3.8 GHz Benchmark Results (4 Server CPUs Pinned `0-3`, 2,000,000 Time-Series Rows)

| Workload / Operation | Measured Result |
|---|---|
| `COPY` load 2,000,000 rows (`batch_rows 200000`) | **4,498 ms** (**444,603 rows/s**); `data.lxdb` allocated **44.98 MiB** |
| `ARCHIVE TABLE ... WHERE ts < '2025-07-01' WITH (delete = true)` (1,000,000 rows: ZSTD Parquet + `OP_DELRANGE`) | **540.6 ms** (**1,849,849 rows/s**), Parquet size **0.63 MiB** (`0.66 B/row`) |
| `CHECKPOINT` space reclamation (`FALLOC_FL_PUNCH_HOLE`) | **15.3 ms**, `data.lxdb` allocated **44.98 MiB → 22.31 MiB** (**-22.67 MiB / -50.4%** OS disk blocks reclaimed) |
| `SELECT count(*) FROM read_parquet(...)` (0/5 columns decoded) | **105.7 ms** |
| `SELECT count(*), avg(temp) FROM read_parquet(...) WHERE ts ∈ 1 week` (RG + col pruned) | **36.4 ms** |
| `SELECT device_id, count(*), avg(temp) FROM read_parquet(...) GROUP BY device_id` (2/5 cols pruned) | **451.6 ms** |
| `UNION ALL` live + archived 2M rows (pushdown agg / full raw) | **445.4 ms** / **825.3 ms** |
| `parquet_metadata(...)` (tail-only footer read, 16 RGs × 5 cols) | **4.5 ms** |
| `CREATE DATABASE inspect_fork TEMPLATE lexdb` (1 ms CoW fork) | **4.6 ms** (incl. `psql` startup) |
| `ALTER TABLE ADD COLUMN` + `RESTORE TABLE` 1,000,000 rows into evolved fork (`batch_rows 200000`) | **3,346.5 ms** (**298,819 rows/s**, primary untouched) |
| Client-side `psql \copy FORMAT parquet` round-trip (51,900 rows, 46.2 KiB) | **33.2 ms** TO / **89.3 ms** FROM |

User documentation: [`docs/lexdb/archiving.md`](../docs/lexdb/archiving.md).
