# Compressed tables

A compressed table keeps more rows in each 4 KiB page of its data file: lexdb packs a leaf of the table's B+tree with
two to three pages' worth of rows, encodes it a column at a time as it does any table, and stores it as one zstd frame
on one page, compressed with a dictionary trained on the table's own rows. TPC-H's `lineitem` takes 49% less disk;
how much a table saves depends mostly on its text, since numbers are already packed tightly in every table.

Compression is a property of the table, set when you create it or later with `ALTER TABLE`, in each door's own
words:

| Door | Compressed | Not compressed (the default) |
|---|---|---|
| PostgreSQL | `CREATE TABLE ... USING compressed` | `USING heap` |
| SQL Server | `WITH (DATA_COMPRESSION = PAGE)` | `NONE`, `ROW` |
| Oracle | `COMPRESS`, `ROW STORE COMPRESS [BASIC \| ADVANCED]`, `COMPRESS FOR OLTP` | `NOCOMPRESS` |

Everything else about the table stays the same: every query, index, constraint, trigger, transaction and isolation
level works as before, and so do replicas, forks and backups. Its indexes are not compressed.

## What it costs and saves

Measured on TPC-H's `lineitem` at scale factor 1 (6,001,215 rows, 16 columns, loaded by one `COPY`), the server on
four cores of the same machine. Scans sum three columns of every row; a lookup reads one row by its key; "cold" is
the first read after a restart, with the file out of the operating system's cache.

| | Not compressed | Compressed |
|---|---:|---:|
| Table on disk | 346 MB | 175 MB (51%) |
| Rows per page | 72 | 142 |
| `COPY` (with the dictionary's training) | 5.9 s | 5.4 s |
| Its checkpoint | 3.0 s | 5.3 s |
| Scan, cold | 332 ms | 379 ms |
| Scan, in memory | 55 ms | 39 ms |
| Lookup by key, cold (median) | 0.25 ms | 0.20 ms |
| Lookup by key, in memory (median) | 0.018 ms | 0.018 ms |
| 20,000 updates of random rows | 3.5 s | 3.4 s |
| Their checkpoint | 0.6 s | 1.4 s |

- **Reads from memory** are as fast as before, and scans a little faster: lexdb's cache holds a compressed leaf
  unpacked, and its leaves hold more rows each.
- **Reads from disk** read half the pages, and unpack each (several at once on lexdb's helper threads): a cold
  scan costs about 15% more on four cores; a lookup reads one page either way.
- **Changes** cost the same while they run; the checkpoint that writes them compresses each changed leaf again,
  two to three times the work of a plain one. Tables that are mostly appended to, and read, gain the most.
- What compresses is mostly text: numbers and dates are already packed to their bits in every table. A table of
  numbers saves little.

Small leaves are not compressed: a leaf that fits a page as it is (the last one of a table, or one just split) is
written plain, since it would take the page all the same.

## Making a table compressed

<!--setup: postgresql
CREATE TABLE events (id bigint PRIMARY KEY, kind text, note text);
INSERT INTO events SELECT g, 'kind ' || (g % 7), 'a note about event ' || g FROM generate_series(1, 2000) g;
-->

### PostgreSQL

`USING compressed` names lexdb's compressed access method; `ALTER TABLE ... SET ACCESS METHOD` writes an existing
table's rows again in the new form (`DEFAULT` and `heap` are the uncompressed one). `pg_class.relam` and `pg_am`
show it.

<!-- example: postgresql -->
```sql
CREATE TABLE events_2025 (id bigint PRIMARY KEY, kind text, note text) USING compressed;
ALTER TABLE events SET ACCESS METHOD compressed;
SELECT c.relname, a.amname FROM pg_class c JOIN pg_am a ON a.oid = c.relam WHERE c.relname LIKE 'events%' AND c.relkind = 'r' ORDER BY 1;
ALTER TABLE events SET ACCESS METHOD DEFAULT;
CREATE TABLE bad (a int) USING columnar;
```

```text
CREATE TABLE
ALTER TABLE
   relname   |   amname
-------------+------------
 events      | compressed
 events_2025 | compressed
(2 rows)

ALTER TABLE
ERROR:  access method "columnar" does not exist
```

### SQL Server

`DATA_COMPRESSION = PAGE` in the table's `WITH (...)`, or in its clustered key's (the table's rows are that index);
`ALTER TABLE ... REBUILD` writes the rows again, with a new setting when one is given. `sys.partitions` shows it on
the table's heap or clustered index. `ROW` is kept and shown but compresses nothing more: lexdb's leaves are always
encoded a column at a time.

<!-- example: tsql -->
```sql
CREATE TABLE dbo.audit (id int PRIMARY KEY, msg nvarchar(200)) WITH (DATA_COMPRESSION = PAGE);
CREATE TABLE dbo.audit_old (id int CONSTRAINT pk_old PRIMARY KEY CLUSTERED WITH (DATA_COMPRESSION = ROW), msg nvarchar(200));
ALTER TABLE dbo.audit_old REBUILD WITH (DATA_COMPRESSION = PAGE);
SELECT OBJECT_NAME(object_id) AS t, index_id, data_compression_desc FROM sys.partitions
WHERE object_id IN (OBJECT_ID('dbo.audit'), OBJECT_ID('dbo.audit_old')) ORDER BY 1;
```

```text
t         index_id data_compression_desc
--------- -------- ---------------------
audit     1        PAGE
audit_old 1        PAGE

(2 rows affected)
```

### Oracle

`COMPRESS` and `ROW STORE COMPRESS [BASIC]` are `BASIC`, `ROW STORE COMPRESS ADVANCED` and `COMPRESS FOR OLTP`
`ADVANCED`; lexdb compresses both the same way. `ALTER TABLE ... COMPRESS` (or `NOCOMPRESS`) applies to the leaves
written from then on, as Oracle's does to new blocks; `ALTER TABLE ... MOVE [clause]` writes the rows again. Hybrid
columnar compression (`COLUMN STORE COMPRESS`) is Exadata's: ORA-64307, as Oracle Database Free gives it.

<!-- example: oracle -->
```sql
CREATE TABLE audit_trail (id NUMBER PRIMARY KEY, msg VARCHAR2(200)) ROW STORE COMPRESS ADVANCED;
CREATE TABLE audit_keep (id NUMBER PRIMARY KEY, msg VARCHAR2(200));
ALTER TABLE audit_keep MOVE COMPRESS;
SELECT table_name, compression, compress_for FROM user_tables WHERE table_name LIKE 'AUDIT%' ORDER BY 1;
CREATE TABLE audit_hcc (id NUMBER) COLUMN STORE COMPRESS FOR QUERY HIGH;
```

```text
Table created.

Table created.

Table altered.

TABLE_NAME  COMPRESSION COMPRESS_FOR
----------- ----------- ------------
AUDIT_KEEP  ENABLED     BASIC
AUDIT_TRAIL ENABLED     ADVANCED

2 rows selected.

ERROR:
ORA-64307: Exadata Hybrid Columnar Compression is not supported for tablespaces on this storage type
```

## Compressing a table that has rows

`SET ACCESS METHOD`, `REBUILD` and `MOVE` copy the table's rows into a new tree inside the statement's transaction,
as a change of a column's type does: the rows are held in memory meanwhile, so a table larger than
`max_statement_mem` (256 MB by default) fails with 53200 unless you raise it. For a large table, it is often quicker
to make a compressed copy and load it: `CREATE TABLE ... USING compressed`, then `COPY` (or
[lexmigrate](migrate-mssql.md) with `--commit-rows`), then swap the names.

Oracle's `ALTER TABLE ... COMPRESS` rewrites nothing: leaves that change afterwards are written compressed, the
others stay as they are until `MOVE`.

## The table's dictionary

zstd compresses a page much better with a dictionary of what the table's pages usually hold: on `lineitem` the
frames are 15% smaller, so a page holds 142 rows instead of 120 (207 MB without one). lexdb trains each compressed
table's dictionary (up to 64 KiB) from its own rows, once:

- when one transaction writes 20,000 rows or more to a compressed table that has none (a `COPY`, an `INSERT ...
  SELECT`, a bulk load's first batch, `ALTER TABLE ... SET ACCESS METHOD`, `REBUILD` or `MOVE`): from those rows,
  before they are written, so the whole load is compressed with it;
- otherwise, after a checkpoint has written 64 compressed leaves of the table without one: from its leaves in
  memory, in the background. The leaves written before keep their compression until they change.

Training takes a fraction of a second (0.15 s on `lineitem`'s sample). A dictionary is kept with the catalog, so it
is logged, checkpointed, copied by backups and read by replicas like any catalog row; a page names the dictionary it
was compressed with. Dictionaries are never removed: pages of a dropped table, or a fork's, may still name one, and
each is at most 64 KiB.

## How it works

The table's leaves are column leaves, as any table's are (see [architecture](architecture.md)), with two differences:

- **Room.** A leaf splits when its rows would no longer compress into one page, instead of when they no longer fit a
  page of columns. lexdb learns each table's compression ratio from the leaves it writes.
- **The page.** A checkpoint writes a leaf that does not fit a plain page as a compressed one (a page of type
  `T_ZLEAF`): its keys and columns, exactly as a plain column page holds them, in one zstd frame (level 3, with the
  table's dictionary). Reading the page gives back the same column leaf, so every reader, scan and lookup works on it
  unchanged.

Pages written this way are read only by a lexdb that knows them: an older lexdb reports them as damaged.

## See also

- [CREATE TABLE (PostgreSQL)](sql/postgresql/create-table.md), [ALTER TABLE (PostgreSQL)](sql/postgresql/alter-table.md)
- [CREATE TABLE (SQL Server)](sql/tsql/create-table.md), [ALTER TABLE (SQL Server)](sql/tsql/alter-table.md)
- [CREATE TABLE (Oracle)](sql/oracle/create-table.md), [ALTER TABLE (Oracle)](sql/oracle/alter-table.md)
- [Bulk loads](bulk-load.md), [Performance](performance.md)
