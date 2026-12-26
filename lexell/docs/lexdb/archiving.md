# Slice archiving & Parquet

Instead of declarative partitioning (`PARTITION BY RANGE`, `ATTACH`/`DETACH PARTITION`), lexdb lets you archive any
historical slice of a regular table on demand (`WHERE ...`), drop it from the live table in milliseconds with
`OP_DELRANGE`, reclaim the freed OS disk blocks automatically via `FALLOC_FL_PUNCH_HOLE`, query the cold Apache Parquet
files directly with `read_parquet(...)`, and restore slices later—even after schema evolution or into a 1 ms
copy-on-write database fork.

You get the full cold-tier lifecycle without picking a rigid partition key up front or carrying partitioning
overhead across the schema, indexes, and planner.

## Why no declarative partitioning — what to use instead

| Classic partition workflow | LexDB equivalent |
|---|---|
| Partition pruning on scans | Automatic columnar zone maps & [skipping indexes](skipping-indexes.md) |
| `DROP TABLE partition` to free disk space | `DELETE ... WHERE <key range>` (`OP_DELRANGE` O(log N) subtree drop) + automatic `FALLOC_FL_PUNCH_HOLE` on `CHECKPOINT` |
| `DETACH PARTITION` + `pg_dump` / backup | `ARCHIVE TABLE t WHERE ... TO 'slice.parquet' WITH (delete = true)` (or client-side `COPY ... WITH (FORMAT parquet)`) |
| Querying detached/cold partitions | `SELECT ... FROM read_parquet('slice.parquet')` (column & row-group pruned) + `UNION ALL` with the live table |
| Re-attaching an old partition after `ALTER TABLE` schema drift | `RESTORE TABLE t FROM 'slice.parquet'` (maps columns by name, fills defaults, ignores dropped cols, coerces widened types, optional `on_conflict = 'nothing'`) |
| Safe ad-hoc inspection of historical data | `CREATE DATABASE inspect TEMPLATE prod` (1 ms CoW fork) + `RESTORE TABLE` inside the fork |

## Enabling server-side archives (`--archive-dir`)

Server-side file operations (`ARCHIVE TABLE`, `RESTORE TABLE`, `read_parquet`, and `parquet_metadata`) are
**disabled by default** and fail with SQLSTATE `42501` until you start `lexdb` with `--archive-dir`:

```sh
lexdb /srv/lexdb --archive-dir /srv/lexdb-archives
```

`--archive-dir` can also be passed to `--replica` instances for read-only `read_parquet` and `parquet_metadata`
queries.

Every path is strictly confined inside `--archive-dir`:

- Only relative paths are accepted (empty paths, NUL bytes, leading `/` or `\`, and trailing `/` are rejected).
- `.` and `..` path segments are rejected.
- Symbolic links are rejected on every path component under `--archive-dir`.
- Writes go to a sibling hidden temporary file (`.tmp-<name>-<pid>-<ns>`), are `fdatasync`ed, and are atomically
  renamed into place with a parent-directory `fsync`.

## Client-side Parquet streaming (`COPY ... WITH (FORMAT parquet)`)

Client-side streaming works with **zero server configuration** and no server filesystem exposure. It uses the
standard PostgreSQL binary `COPY` wire flow, so `psql \copy` and any PostgreSQL client work directly:

```sql
COPY metrics TO STDOUT WITH (FORMAT parquet);
COPY (SELECT * FROM metrics WHERE ts < '2025-07-01') TO STDOUT
    WITH (FORMAT parquet, compression = 'zstd', row_group_rows = 65536);
COPY metrics FROM STDIN WITH (FORMAT parquet, batch_rows = 200000);
```

```sh
psql -c "\copy metrics TO 'metrics.parquet' WITH (FORMAT parquet)"
psql -c "\copy metrics FROM 'metrics.parquet' WITH (FORMAT parquet, batch_rows 200000)"
```

| Option | Direction | Default | What it does |
|---|---|---|---|
| `compression` | `TO` only | `'zstd'` | `'zstd'` or `'none'` (`'uncompressed'`). |
| `row_group_rows` | `TO` only | `65536` | Rows per Parquet row group. |
| `batch_rows` | `FROM` only | `0` (single txn) | Commit every N rows as its own transaction (cannot run inside `BEGIN ... COMMIT`). |

`COPY FROM` maps Parquet columns by name when no explicit column list is given, so evolved schemas load cleanly.
`HEADER`, `DELIMITER`, `NULL`, `QUOTE`, `ESCAPE`, and `FORCE_*` options are rejected in `parquet` mode.

## Archiving & purging (`ARCHIVE TABLE`)

`ARCHIVE` is a contextual keyword (tables and columns named `archive` remain valid).

```sql
ARCHIVE TABLE metrics
WHERE ts < '2025-07-01'
TO 'metrics_2025_h1.parquet'
WITH (
    delete = true,
    overwrite = false,
    compression = 'zstd',
    row_group_rows = 65536
);
```

| Option | Default | What it does |
|---|---|---|
| `delete` | `false` | Delete the archived slice from the table in the same MVCC transaction. |
| `overwrite` | `false` | Refuse to replace an existing archive file (`42P07`) unless `true`. |
| `compression` | `'zstd'` | `'zstd'` or `'none'` (`'uncompressed'`). |
| `row_group_rows` | `65536` | Rows per Parquet row group (bounds writer memory to one row group). |

- Requires `SELECT` privilege on the table, and `DELETE` privilege when `delete = true`.
- Generated columns are excluded on export and recomputed on restore.
- **Single-snapshot atomicity:** the export reads the exact MVCC snapshot and, when `delete = true`, deletes the
  matching rows in the same transaction. In auto-commit mode the temp file is renamed into place only after the
  transaction commits (and removed if the delete or commit fails). Inside an explicit `BEGIN ... COMMIT` block the
  temp file is renamed after `DELETE` succeeds.
- **`OP_DELRANGE` fast path:** when `WHERE` is a primary-key prefix range (such as `ts < '2025-07-01'` on a table
  keyed by `(ts, ...)`), `delete = true` automatically invokes lexdb's O(log N) subtree range delete instead of
  row-by-row deletion.
- Returns command tag `ARCHIVE <n>`.

## Automatic OS space reclamation (`FALLOC_FL_PUNCH_HOLE`)

After a bulk delete (`OP_DELRANGE` or `ARCHIVE ... WITH (delete = true)`), `DROP TABLE`, or `TRUNCATE`, lexdb
automatically returns retired freed page runs in `data.lxdb` to the operating system filesystem via
`fallocate(FALLOC_FL_PUNCH_HOLE | FALLOC_FL_KEEP_SIZE)` during `CHECKPOINT`.

Hole punching is designed to be safe and zero-overhead for normal OLTP traffic:

- **Crash-safe:** runs only after checkpoint metadata marking those pages free is durable.
- **Replica-safe:** pages held for an active replica checkpoint are parked until the replica advances past it.
- **Fork-safe:** CoW-shared pages are never freed or punched while any fork still references them.
- **Race-free:** pages stay out of the in-memory freelist while being punched, so no writer can allocate them
  concurrently.
- **Zero extra syscalls on small OLTP churn:** by default, a run is punched only if it is at least 4 pages
  (16 KiB), unless the checkpoint retires 64 or more pages (256 KiB) in total, in which case every retired run is
  punched for full reclamation.
- Unsupported filesystems (`EOPNOTSUPP`, `ENOSYS`, `EINVAL`) are ignored gracefully.

Tune or disable hole punching with environment variables:

| Variable | Default | What it does |
|---|---|---|
| `LEXDB_PUNCH_HOLE` | on | Set to `0` to disable `FALLOC_FL_PUNCH_HOLE` reclamation. |
| `LEXDB_PUNCH_MIN_PAGES` | `4` | Minimum contiguous freed pages to punch when total retired pages in a checkpoint are below 64. |

## Restoring slices (`RESTORE TABLE`)

`RESTORE` is a contextual keyword (tables and columns named `restore` remain valid).

```sql
RESTORE TABLE metrics
FROM 'metrics_2025_h1.parquet'
WITH (on_conflict = 'error', batch_rows = 200000);
```

| Option | Default | What it does |
|---|---|---|
| `on_conflict` | `'error'` | `'error'` fails on primary/unique key collisions (`23505`); `'nothing'` skips conflicting rows for idempotent re-restores. |
| `batch_rows` | `0` (single txn) | Commit every N rows as its own transaction (cannot run inside `BEGIN ... COMMIT`). |

Requires `INSERT` privilege on the target table and returns command tag `RESTORE <n>`.

### Schema evolution rules

Columns are matched **case-insensitively by name** between the Parquet file and the current table definition:

- **Added columns** (in the table, absent from Parquet) receive the column's `DEFAULT` expression, or `NULL` if no
  default exists (still checked against `NOT NULL`). Generated columns are recomputed automatically.
- **Dropped columns** (in Parquet, absent from the table) are skipped and not decoded.
- **Widened or compatible types** (for example `int4` → `int8`, `varchar(20)` → `text`, `numeric(10,2)` →
  `numeric(18,4)`) are coerced to the table's current column type.

### Inspecting historical data in a 1 ms fork

Because database forks are copy-on-write, you can restore an old slice into an isolated fork—even after running
`ALTER TABLE` on the fork—without touching production:

```sql
CREATE DATABASE inspect_fork TEMPLATE lexdb;
\c inspect_fork
ALTER TABLE metrics ADD COLUMN region text DEFAULT 'us-east';
RESTORE TABLE metrics FROM 'metrics_2025_h1.parquet' WITH (batch_rows = 200000);
-- query or test against the restored slice safely, then:
\c lexdb
DROP DATABASE inspect_fork;
```

See [Databases, forks and test databases](databases.md) for more fork patterns.

## Querying archived Parquet files directly

### `read_parquet(...)`

Query cold Parquet slices directly in SQL without restoring them. The schema is discovered automatically from the
Parquet footer, and multiple files with compatible schemas can be passed to one call:

```sql
SELECT count(*), avg(temp)
FROM read_parquet('metrics_2025_h1.parquet')
WHERE ts >= '2025-03-01' AND ts < '2025-03-08';

SELECT device_id, count(*)
FROM read_parquet('jan.parquet', 'feb.parquet')
GROUP BY device_id;
```

Combine live and archived rows with `UNION ALL` or `JOIN` as with any table:

```sql
SELECT date_trunc('month', ts) AS month, count(*), avg(temp)
FROM (
    SELECT ts, temp FROM metrics
    UNION ALL
    SELECT ts, temp FROM read_parquet('metrics_2025_h1.parquet')
) s
GROUP BY 1
ORDER BY 1;
```

Two automatic optimizations apply during `read_parquet` scans:

- **Column pruning:** only columns referenced by the enclosing query are decompressed and decoded (`SELECT count(*)`
  decodes zero columns).
- **Row-group min/max pruning:** simple predicate bounds (`=`, `<`, `<=`, `>`, `>=`, `BETWEEN`) on `read_parquet`
  columns are checked against each row group's Parquet `Statistics`; row groups guaranteed not to match are skipped
  without reading or decompressing their data pages.

### `parquet_metadata(...)`

Inspect row-group layout, codecs, sizes, null counts, and min/max bounds from a tail-only footer read:

```sql
SELECT row_group, column_name, physical_type, codec,
       num_values, null_count, compressed_bytes, uncompressed_bytes,
       min_value, max_value
FROM parquet_metadata('metrics_2025_h1.parquet');
```

## Standard Apache Parquet interop

lexdb writes standard **Apache Parquet v1.0** files (`ZSTD` by default, or `UNCOMPRESSED`) with Thrift Compact
Protocol metadata and per-row-group `min_value` / `max_value` statistics, readable directly by DuckDB, PyArrow,
Polars, Spark, and ClickHouse.

- Standard logical types are emitted for dates, timestamps, `JSON`, `UTF8`, integers, floats, booleans, and raw
  bytes.
- A `lexdb:schema` key-value metadata entry records each column's exact lexdb OID and typmod so round-trips preserve
  exact SQL types (`timestamptz` vs `timestamp`, `uuid`, `numeric`, `jsonb`, `interval`, arrays, and enums).
- The reader also supports `RLE_DICTIONARY` / `PLAIN_DICTIONARY` encodings and external `DECIMAL` / `UUID`
  physical representations so files produced by DuckDB, PyArrow, or Polars can be queried and restored directly.

## Measured performance

Measured at a fixed **3.8 GHz** CPU clock with **4 server CPUs pinned (`0-3`)** on **2,000,000** time-series rows:

| Operation | Measured result |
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
| Binary `.text` footprint (`-O`) | **11,325,123 B** (`+196 KB` / `+1.76%` vs `main` `11,129,016 B`) |

## See also

- [Server options](server-options.md)
- [Bulk loading](bulk-load.md)
- [Databases, forks and test databases](databases.md)
- [Compressed tables](compression.md)
- [Design doc: lexdb-archive.md](../../design/lexdb-archive.md)
