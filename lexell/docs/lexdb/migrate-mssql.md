# Migrating from SQL Server (and dumping LexDB TDS) with `lexmigrate`

`lexmigrate` is a native, zero-driver migration, dump, and restore CLI written in Lexell that speaks **SQL Server's TDS 7.4 wire protocol and T-SQL dialect** end-to-end.

Because LexDB has a native SQL Server door (`--tds`), migrating through TDS instead of converting to PostgreSQL SQL preserves everything SQL Server applications rely on:

- **SQL Server collations** (`SQL_Latin1_General_CP1_CI_AS`, `Latin1_General_CS_AS`, etc. — in LexDB, collations live in the SQL Server door)
- **Native SQL Server types** (`tinyint`, `smallint`, `int`, `bigint`, `bit`, `decimal`/`numeric`, `money`/`smallmoney`, `real`, `float`, `char`/`varchar(n|max)`, `nchar`/`nvarchar(n|max)`, `text`/`ntext`, `binary`/`varbinary(n|max)`, `image`, `date`, `time(p)`, `datetime`, `smalldatetime`, `datetime2(p)`, `datetimeoffset(p)`, `uniqueidentifier`, `xml`, and `rowversion` mapped to `varbinary(8)`)
- **`IDENTITY(seed, increment)`** columns (values preserved via TDS bulk load, sequence automatically advanced past the maximum loaded ID)
- **Defaults, `KEEP_NULLS`, and computed columns** (`PERSISTED` and virtual)
- **Constraints and indexes**: `PRIMARY KEY`, `UNIQUE`, `CHECK` (including `WITH NOCHECK` / disabled constraints), `FOREIGN KEY` (including self-references, cycles, `ON DELETE`/`ON UPDATE` actions, and disabled/untrusted FKs), `DESC`, `INCLUDE (...)`, and filtered `WHERE ...` indexes
- **Sequences, table types, views (including `WITH SCHEMABINDING` indexed views), and T-SQL functions/procedures** (replayed verbatim from `sys.sql_modules`)
- **Works against both real SQL Server (2019 / 2022 / 2025) and LexDB's own `--tds` endpoint** (so it also serves as a logical backup/export tool for LexDB)

---

## Build

```sh
lexell/compiler/out/lxlc lexell/cmd/lexmigrate.lxl -O -o lexmigrate
```

No ODBC driver, JDBC runtime, or `sqlcmd`/`bcp` installation is required.

---

## Quick start

### 1. Inspect a source SQL Server database (dry run)

```sh
./lexmigrate mssql inspect \
  --from "Server=sql.example.com,1433;Database=appdb;UID=sa;PWD=...;Encrypt=yes;TrustServerCertificate=yes"
```

Prints an object inventory (schemas, table types, sequences, tables, constraints, indexes, views, routines, triggers) and a compatibility report flagging alias-type unfoldings, CLR objects, or unsupported column types before touching anything.

### 2. Direct live migration (`SQL Server → LexDB`)

Streams rows straight from source TDS (`sqlserver.stream`) into target LexDB TDS bulk copy (`INSERT BULK ... WITH (KEEP_NULLS)`) in fixed-size batches — constant memory, binary end-to-end, no temporary disk space:

```sh
# Start LexDB with its SQL Server (TDS) door enabled
./lexdb ./data 127.0.0.1:5433 --tds 127.0.0.1:1433

# Stream schema + data + post-DDL + row-count verification
./lexmigrate mssql migrate \
  --from "Server=sql.example.com,1433;Database=appdb;UID=sa;PWD=...;Encrypt=yes;TrustServerCertificate=yes" \
  --to   "Server=127.0.0.1,1433;Database=lexdb;UID=sa;PWD=x;Encrypt=no"
```

> [!TIP]
> To keep passwords out of shell history, set `LEXMIGRATE_FROM` and `LEXMIGRATE_TO` in the environment and omit `--from` / `--to`.

### 3. Dump to a portable bundle and restore later

Use `dump` + `restore` for offline transfers, air-gapped environments, inspectable/editable T-SQL DDL, or logical backups of a LexDB server:

```sh
# Dump from SQL Server (or from LexDB's --tds endpoint)
./lexmigrate mssql dump \
  --from "Server=sql.example.com,1433;Database=appdb;UID=sa;PWD=...;Encrypt=yes;TrustServerCertificate=yes" \
  --out  ./appdb_dump

# Restore into a fresh LexDB
./lexmigrate mssql restore \
  --in ./appdb_dump \
  --to "Server=127.0.0.1,1433;Database=lexdb;UID=sa;PWD=x;Encrypt=no"
```

#### Dump bundle layout

```text
appdb_dump/
├── manifest.json                 # Source metadata, table list, row counts, warnings
├── report.txt                    # Human-readable compatibility report
├── 01_pre.sql                    # Native T-SQL: schemas, table types, sequences, tables (GO-delimited)
├── 02_post.sql                   # Native T-SQL: UNIQUE, indexes, CHECK, FK, views, indexed views, procs/funcs, sequence restarts
└── data/
    ├── 1_dbo_customers.lxrd.zst  # Streaming binary row file (zstd-compressed; --no-compress writes .lxrd)
    └── 2_dbo_orders.lxrd.zst
```

Because `01_pre.sql` and `02_post.sql` are plain `GO`-delimited T-SQL, you can inspect or hand-edit schema adjustments before running `restore`.

---

## Command-line options

| Option | Commands | Description |
|---|---|---|
| `--from DSN` | `inspect`, `migrate`, `dump` | Source SQL Server or LexDB TDS connection string (fallback: `LEXMIGRATE_FROM`). |
| `--to DSN` | `migrate`, `restore` | Target LexDB TDS connection string (fallback: `LEXMIGRATE_TO`). |
| `--out DIR` | `dump` | Output directory for the dump bundle. |
| `--in DIR` | `restore` | Input dump bundle directory. |
| `--schema NAME` | `inspect`, `migrate`, `dump`, `restore` | Include only objects in this schema (repeatable). |
| `--table [S.]NAME` | `inspect`, `migrate`, `dump`, `restore` | Include only this table (repeatable; bare names default to `dbo`). |
| `--exclude-table [S.]NAME` | `inspect`, `migrate`, `dump`, `restore` | Exclude this table (repeatable). |
| `--where [S.]TABLE=EXPR` | `inspect`, `migrate`, `dump`, `restore` | Filter a table's rows using a SQL `WHERE` predicate (repeatable; multiple rules for the same table combine with `AND`). On `migrate`/`dump`/`inspect` the predicate runs on the source server; on `restore` it filters rows client-side while streaming `.lxrd[.zst]` files. |
| `--schema-only` | `migrate`, `dump`, `restore` | Transfer/emit DDL only, skipping table rows. |
| `--data-only` | `migrate`, `restore` | Transfer table rows only, skipping DDL. |
| `--no-indexes` | `migrate`, `restore` | Skip creating secondary indexes (`CREATE ... INDEX` on tables and indexed views) so they can be built later with `--indexes-only`. Primary keys and constraints still apply. |
| `--indexes-only` | `migrate`, `restore` | Create only the secondary indexes skipped by `--no-indexes` (skips pre-DDL, table data, and other post-DDL). Combines with `--table`/`--schema` to build indexes per table. |
| `--compress-tables` | `migrate`, `dump`, `restore` | Create all tables in LexDB's [compressed storage form](compression.md) (`WITH (DATA_COMPRESSION = PAGE)`), even when the source table is uncompressed. |
| `--compress-table [S.]NAME` | `migrate`, `dump`, `restore` | Create the named table in compressed storage (`WITH (DATA_COMPRESSION = PAGE)`) (repeatable). |
| `--batch-size N` | `migrate`, `dump`, `restore` | Rows per streaming batch (default: `2000`). |
| `--commit-rows N` | `migrate`, `restore` | Rows per committed bulk load (default: `100000`); `0` loads each table in one transaction. See [Loading tables larger than memory](#loading-tables-larger-than-memory). |
| `--no-compress` | `dump` | Write uncompressed `.lxrd` files instead of `.lxrd.zst`. |
| `--no-verify` | `migrate`, `restore` | Skip post-load `COUNT(*)` verification across every migrated table. |
| `--skip-unsupported` | `inspect`, `migrate`, `dump` | Omit unsupported column types (e.g., `hierarchyid`, `geography`, `geometry`, `sql_variant`) instead of aborting. |
| `--continue-on-error` | `migrate`, `restore` | Collect DDL/module errors and finish remaining objects rather than stopping at the first error. |
| `-v`, `--verbose` | `migrate`, `restore` | Print every executed DDL batch. |

### Loading tables larger than memory

A table's rows go into LexDB as a series of bulk loads of `--commit-rows` rows each (100,000 by default), and each load commits on its own, as `bcp -b` and `SqlBulkCopy.BatchSize` do. LexDB keeps an open transaction's rows in memory until it commits, so this keeps the server's memory near its cache budget (`--cache-mb`) however large the table is. lexmigrate itself holds one `--batch-size` batch at a time.

Measured with 5 million rows (1 GB) restored into a server started with `--cache-mb 256`:

| `--commit-rows` | Server's peak memory | Restore time |
|---|---|---|
| `100000` (default) | 496 MB | 10.4 s |
| `1000000` | 1,700 MB | 9.6 s |
| `0` (one transaction per table) | 4,256 MB | 7.7 s |

The server's memory settles at about two to three times `--cache-mb`, which defaults to a quarter of the machine's memory. To keep a large load in a smaller footprint, start the server with a lower `--cache-mb`.

The indexes and unique constraints are made after the rows are in. Each `CREATE INDEX` sorts its entries in a fixed amount of memory (64 MB, spilling to a temporary file past it) and writes a large index in commits of its own, so building them keeps the server near its cache budget too, whatever the table's size. See [Building indexes on large tables](bulk-load.md#building-indexes-on-large-tables).

> [!IMPORTANT]
> With `--commit-rows` above `0`, a table whose load fails keeps the rows of the loads that committed before the failure. Empty the table (`TRUNCATE TABLE`) before you load it again. `--commit-rows 0` loads each table all or nothing, but needs memory for the whole table, and one transaction's log records are limited to 4 GB (error 54000).

### Filtering large tables (`--where`)

Use `--where [SCHEMA.]TABLE=EXPR` (repeatable) to migrate only a slice of a large table — for example, the last year of data — either on extraction (`migrate` / `dump`) or while importing from an existing dump bundle (`restore`):

```sh
# Extract only 2025+ rows of dbo.events during dump or live migrate
./lexmigrate mssql migrate \
  --from "$LEXMIGRATE_FROM" --to "$LEXMIGRATE_TO" \
  --where "dbo.events=created_at >= '2025-01-01'"

# Or filter client-side while restoring from a full dump bundle
./lexmigrate mssql restore \
  --in ./appdb_dump --to "$LEXMIGRATE_TO" \
  --where "dbo.events=created_at >= DATEADD(year, -1, GETDATE())"
```

- On `migrate` and `dump`, `EXPR` is sent to the source SQL engine as `WHERE (EXPR)`, and post-load verification counts matching source rows with the same predicate.
- On `restore`, `lexmigrate` compiles and evaluates `EXPR` client-side while streaming `.lxrd[.zst]` rows before sending them to LexDB, supporting SQL 3-valued `NULL` logic, comparisons (`=`, `!=`, `<>`, `<`, `<=`, `>`, `>=`), `AND`/`OR`/`NOT`, `IS [NOT] NULL`, `[NOT] BETWEEN`, `[NOT] IN`, `[NOT] LIKE`, arithmetic, `CAST`, `COALESCE`/`ISNULL`, `LOWER`/`UPPER`/`TRIM`/`LEN`, `YEAR`/`MONTH`/`DAY`, `GETDATE()`/`GETUTCDATE()`/`CURRENT_TIMESTAMP`, and `DATEADD(...)` (string comparisons are exact; use `LOWER(...)` for case-insensitive matching).
- An unrecognized `--where` table name fails before any data moves so a typo cannot accidentally load an entire table unfiltered.

### Passing SQL Server table hints (`--hint`)

When a filtered extraction query gets a poor execution plan on SQL Server, pass `--hint [SCHEMA.]TABLE=HINT` (repeatable; alias `--table-hint`) to emit `WITH (<HINT>)` on the upstream `SELECT` and source-side `COUNT(*)` verification queries:

```sh
# Force a specific index (and NOLOCK) when extracting a large filtered table
./lexmigrate mssql migrate \
  --from "$LEXMIGRATE_FROM" --to "$LEXMIGRATE_TO" \
  --where "dbo.events=created_at >= '2025-01-01'" \
  --hint "dbo.events=INDEX(IX_events_created_at), NOLOCK"
```

- Accepts bare hints (`INDEX(ix_foo)`, `INDEX(ix_foo), NOLOCK`, `FORCESEEK`) or wrapped forms (`WITH (INDEX(ix_foo))`, `(NOLOCK)`). Multiple `--hint` flags for the same table are joined with `, ` inside a single `WITH (...)` clause.
- Applies to source queries in `inspect`, `migrate`, and `dump` (target verification counts on LexDB do not apply the source hint). Unrecognized table names fail fast before any data moves.

### Deferring index creation (`--no-indexes` / `--indexes-only`)

To finish loading tables first and build secondary indexes as a separate step later:

```sh
# Step 1: schema, data, constraints, views, routines, triggers — skip secondary indexes
./lexmigrate mssql migrate --from "$LEXMIGRATE_FROM" --to "$LEXMIGRATE_TO" --no-indexes

# Step 2 (later): build secondary indexes (optionally scoped with --table / --schema)
./lexmigrate mssql migrate --from "$LEXMIGRATE_FROM" --to "$LEXMIGRATE_TO" --indexes-only
```

The same two-step workflow works with `restore --in DIR --to DSN --no-indexes` followed by `restore --in DIR --to DSN --indexes-only` (including on existing dump bundles).

### Importing into compressed tables (`--compress-tables` / `--compress-table`)

Pass `--compress-tables` to create every migrated or restored table in LexDB's [compressed storage form](compression.md) (`WITH (DATA_COMPRESSION = PAGE)`), or `--compress-table [S.]NAME` (repeatable) to compress selected tables even when the source table is uncompressed:

```sh
# Compress all tables on restore, even from an uncompressed SQL Server dump
./lexmigrate mssql restore --in ./appdb_dump --to "$LEXMIGRATE_TO" --compress-tables

# Or compress only specific large tables during live migration
./lexmigrate mssql migrate --from "$LEXMIGRATE_FROM" --to "$LEXMIGRATE_TO" \
  --compress-table dbo.events --compress-table dbo.audit_log
```

Source tables that already use `DATA_COMPRESSION = PAGE` in `sys.partitions` preserve `WITH (DATA_COMPRESSION = PAGE)` automatically. With the default `--commit-rows 100000`, LexDB automatically trains each compressed table's zstd dictionary on the first batch.

---

## How SQL Server-specific features are handled

- **User-defined alias types (`CREATE TYPE dbo.ShortName FROM nvarchar(50)`):** Automatically unfolded to their underlying SQL Server system type and logged as an `[INFO]` note in the report.
- **`decimal(p, 0)` / `numeric(p, 0)` `IDENTITY` columns:** Translated to `int IDENTITY` (for precision ≤ 9) or `bigint IDENTITY` (for precision ≥ 10) because LexDB requires an integer type for identity columns, logged as `[INFO]`. Source values are converted to integers during migration/dump, and `decimal`/`numeric` foreign keys referencing the translated column continue to work.
- **`rowversion` / `timestamp` columns:** Mapped to `varbinary(8)` so the raw 8-byte values are preserved verbatim during migration (logged as `[INFO]`).
- **DML Triggers:** Migrated in post-data DDL (`02_post.sql` / `applyPostSchema`) after data loading and view/routine creation, preserving `AFTER` and `INSTEAD OF` triggers (on tables and views) and disabled state (`DISABLE TRIGGER`).
- **Synonyms, CLR objects, and XML/spatial/columnstore indexes:** Detected from `sys.objects` and `sys.indexes`, skipped cleanly, and listed in the compatibility report (`[WARN]`).
- **Unsupported column types (`hierarchyid`, `geography`, `geometry`, `sql_variant`, CLR UDTs):** Flagged as `[ERROR]` and abort before modifying the target unless `--skip-unsupported` is passed, in which case those columns are omitted with a `[WARN]`.
- **View and routine dependencies:** Post-data DDL runs constraints and table indexes first, then views (with automatic multi-pass dependency resolution), then indexed-view indexes (clustered first), then functions/procedures (multi-pass), and finally `ALTER SEQUENCE ... RESTART WITH` to restore exact sequence positions.
- **Migrating from PostgreSQL instead?** Use standard `pg_dump` / `pg_restore` directly over LexDB's PostgreSQL door — see [Restoring PostgreSQL backups](pg-restore.md).
