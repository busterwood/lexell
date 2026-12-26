# LexDB

LexDB is a fast, full-featured SQL database server written in [Lexell](README.md). It ships as a single native executable (`11.8 MB` built with `-O`, `11.2 MB` with `--strip`, `11.13 MB` `.text` across `193,503` LOC) built for modern NVMe/SSD storage, and handles **OLTP transactions**, **columnar analytics**, and **SQL:2023 property graphs** in one single-engine vectorized pipeline — with no locks, no page latches, and no separate analytics or graph database to maintain.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexdb-summary-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexdb-summary-light.svg">
  <img alt="LexDB speedup relative to PostgreSQL 18.6 across TPC-H, ClickBench, OLTP, bulk load, JSONBench, JSON output, and property graphs at fixed 3.8 GHz" src="lexell/docs/charts/lexdb-summary-light.svg">
</picture>

*(Measured apples-to-apples against PostgreSQL 18.6 on the same 4 physical cores at fixed 3.8 GHz — see [Performance out of the box](#performance-out-of-the-box) and the [full LexDB performance report](lexell/docs/lexdb/performance.md).)*

One server speaks **three native wire protocols and SQL dialects simultaneously** over the same tables and catalog:

- **PostgreSQL** (`pgwire`, PostgreSQL SQL)
- **SQL Server** (`TDS`, T-SQL, batches, collations, `TOP`, `@variables`)
- **Oracle** (`TNS`, Oracle SQL & PL/SQL, `NUMBER`, `VARCHAR2`, `DUAL`, packages)

Existing drivers and tools — `psql`, `pgbench`, `libpq`, JDBC, ODBC, `sqlcmd`, `SqlClient`, `SQLcl`, and Lexell's own database clients — connect unchanged, see that database's own catalog views and error codes, and share one live database underneath.

```mermaid
flowchart LR
    pgc["PostgreSQL Clients<br/>psql, libpq, JDBC, psycopg"] -->|"pgwire :5433"| evloop
    tdsc["SQL Server Clients<br/>sqlcmd, EF Core, ODBC"] -->|"TDS :1433"| evloop
    tnsc["Oracle Clients<br/>SQLcl, ODP.NET, oracledb"] -->|"TNS :1521"| evloop

    subgraph proc["One LexDB Process (single-threaded, zero locks)"]
        evloop["io_uring Event Loop<br/>cooperative sessions & group commit"] --> btree["CoW Columnar B+trees<br/>one shared catalog & tables"]
    end

    btree -->|"io_uring async I/O"| disk["NVMe / SSD<br/>data.lxdb + WAL"]

    classDef cPg fill:#336791,stroke:#1e4060,color:#ffffff
    classDef cTds fill:#b91c1c,stroke:#991b1b,color:#ffffff
    classDef cTns fill:#c2410c,stroke:#9a3412,color:#ffffff
    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cPurple fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class pgc cPg
    class tdsc cTds
    class tnsc cTns
    class evloop cBlue
    class btree cPurple
    class disk cGreen
    style proc fill:none,stroke:#0969da,stroke-width:2px
```

---

## Why the design is different

LexDB follows the exact same **shared-nothing** architecture as the [Lexell language](README.md#concurrency-the-right-tool-for-each-problem):

- **One event loop, zero locks.** Every client connection runs as a lightweight cooperative task on a single thread using Linux `io_uring` for both network sockets and disk I/O. Only one task runs at a time, and a commit never yields partway through — so there are no mutexes, no spinlocks, no page latches, and no lock-ordering deadlocks anywhere in the storage engine.
- **Copy-on-write columnar B+trees.** Tables are stored as B+trees whose leaves pack rows column by column. Pages referenced by the last checkpoint are never overwritten in place, so power loss cannot corrupt a page and there is no doublewrite buffer, no full-page logging, and no undo pass on crash recovery. Commits arriving in the same event-loop turn automatically share one durable flush (`group commit`).
- **One store for OLTP and analytics.** Point lookups traverse the B+tree straight to a row, while scans, filters, joins, and aggregations read only the columns a query needs and process them in vectorized batches through a cost-based optimizer and adaptive two-level hash aggregation.
- **Strong consistency without blocking.** Transactions run at `READ COMMITTED` by default in every door, as in PostgreSQL, SQL Server and Oracle, and at `SERIALIZABLE` (true serializability, phantoms included) when asked for; constraints hold at both. Read-only queries run against clean snapshots: readers never block writers, and writers never block readers.
- **Scale reads across cores with read replicas.** Just as Lexell services scale across cores with separate worker processes, LexDB scales reads with shared-nothing read-replica processes (`lexdb ./data --replicas 3`). Replicas follow the master's write-ahead log in real time — staying within **0.17–0.20 ms median / 0.34–0.37 ms p99** under heavy mixed load — and route read-only clients using each protocol's native mechanism (`target_session_attrs`, `ApplicationIntent=ReadOnly`, Oracle read-only service).

```mermaid
flowchart LR
    rw["Read / Write Clients"] --> primary["Primary Process (Core 0)<br/>writes, queries & WAL"]
    ro["Read-Only Clients<br/>target_session_attrs / ReadOnly"] -->|"routed to replicas"| replicas
    primary -.->|"real-time WAL stream<br/>(0.17–0.20 ms p50 lag)"| replicas

    subgraph replicas["Shared-Nothing Read Replicas (Cores 1..3)"]
        r1["Replica 1<br/>own event loop & cache"]
        r2["Replica 2<br/>own event loop & cache"]
        r3["Replica 3<br/>own event loop & cache"]
    end

    classDef cSlate fill:#334155,stroke:#1e293b,color:#ffffff
    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cTeal fill:#0f766e,stroke:#115e59,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class rw cSlate
    class primary cBlue
    class ro cTeal
    class r1,r2,r3 cGreen
    style replicas fill:none,stroke:#1a7f37,stroke-width:2px
```

---

## Standout features you rarely find together

Beyond standard relational SQL (joins, CTEs, subqueries, window functions, secondary B+tree indexes, foreign keys, views, stored procedures and functions, roles, and fast native bulk loading via `COPY`, `bcp`/`SqlBulkCopy`, and Oracle array DML), LexDB ships several rare SQL capabilities — many of them unavailable in PostgreSQL or SQL Server today:

### 1. Database-wide `CREATE ASSERTION` across all three doors

The SQL standard's `CREATE ASSERTION` lets you enforce invariants that span multiple rows or multiple tables — "no order without an active customer", "total allocations never exceed capacity", "no two rows in a group can both be primary" — without fragile application-level checks or trigger spaghetti.

Today, **only Oracle AI Database 26ai ships `CREATE ASSERTION`** — neither PostgreSQL nor SQL Server supports it. LexDB implements `CREATE ASSERTION` (`NOT EXISTS`, `EXISTS`, `ALL (...) SATISFY (...)`, including `DEFERRABLE` / `INITIALLY DEFERRED`) across **all three doors**. Define an assertion once in any door and LexDB enforces it automatically on every write path from *every* door (`INSERT`, `UPDATE`, `DELETE`, `MERGE`, `COPY`, `bcp`/`SqlBulkCopy`, Oracle array DML, and `TRUNCATE`), with join-key concurrency locking so two concurrent transactions can never race past an invariant together.

```sql
CREATE ASSERTION no_overbooked_accounts CHECK (
  NOT EXISTS (
    SELECT 1 FROM accounts a, holds h
    WHERE h.account_id = a.id AND h.amount > a.balance
  )
);
```

See [Assertions in the three doors](lexell/docs/lexdb/assertions.md).

### 2. Waiting for new data with `SELECT ... WAIT` (and `WAIT FOR LSN`)

Because every LexDB connection is a lightweight cooperative task on the `io_uring` event loop — not a heavy OS thread or forked backend process — **thousands of clients can park directly inside the database waiting for new rows to commit** with minimal memory and zero polling.

Append `WAIT n SECONDS` (or `MILLISECONDS`) to any indexed cursor query to turn an ordinary table into a transactional event stream across all three doors. If matching rows are already there, it returns immediately; if not, the task parks and wakes the instant a commit adds matching rows — and you can advance the consumer's offset in the **exact same ACID transaction** (no polling loop, no separate message broker, no dual-write problem):

```sql
BEGIN;
SELECT seq, body FROM event
WHERE topic = 'order' AND seq > $1
ORDER BY seq LIMIT 10
WAIT 30 SECONDS;

UPDATE consumer SET last_seen = $2 WHERE name = 'mailer' AND last_seen = $1;
COMMIT;
```

```mermaid
flowchart LR
    subgraph typical["Typical Stack: Separate Message Broker"]
        p1["Producer"] --> db1["Database"]
        p1 -.->|"dual-write / outbox"| mq["Kafka / RabbitMQ"]
        mq --> c1["Consumer"]
        c1 --> db1
    end

    subgraph lexwait["With LexDB: SELECT ... WAIT (no broker)"]
        p2["Producer"] -->|"INSERT + COMMIT"| db2["LexDB<br/>event + consumer tables"]
        db2 -->|"wakes parked task<br/>(zero polling)"| c2["Consumer"]
        c2 -->|"UPDATE offset + COMMIT<br/>(same ACID txn)"| db2
    end

    classDef cMuted fill:#475569,stroke:#334155,color:#ffffff
    classDef cRed fill:#b91c1c,stroke:#991b1b,color:#ffffff
    classDef cTeal fill:#0f766e,stroke:#115e59,color:#ffffff
    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    class p1,db1,c1 cMuted
    class mq cRed
    class p2,c2 cTeal
    class db2 cBlue
    style typical fill:none,stroke:#94a3b8,stroke-width:1.5px,stroke-dasharray:5 3
    style lexwait fill:none,stroke:#0969da,stroke-width:2px
```

On read replicas, PostgreSQL 19's **`WAIT FOR LSN`** gives clients zero-polling read-your-writes consistency: wait for a replica to replay the master's commit position (`WAIT FOR LSN '0/00000005' WITH (TIMEOUT '1s')`) before running your read.

See [SELECT ... WAIT](lexell/docs/lexdb/sql/postgresql/select-wait.md) and [WAIT FOR LSN](lexell/docs/lexdb/sql/postgresql/wait-for-lsn.md).

### 3. Incremental materialized views & data skipping indexes

In most databases (including PostgreSQL), materialized views are static snapshots that require expensive full `REFRESH` scans and force you to rewrite every application query to name the view. LexDB removes both limits across all three doors:

- **Automatic incremental maintenance (`FAST`).** Inserts, updates, deletes, and bulk loads update only the affected summary rows in **under 1 ms** — supporting cascading multi-level rollup DAGs, composable **HyperLogLog++ / t-digest sketches** for approximate distinct counts and percentiles, and sharded append-only delta trees (`refresh = 'realtime'`) for high-contention hot keys (**21,885 durable commits/s**).
- **Transparent query rewrite (`query_rewrite = true`).** Your application keeps querying the base tables unchanged; the planner automatically rewrites coarser rollups, filtered slices, `DATE_TRUNC` groupings, exact `COUNT(DISTINCT)` over MV keys, and dimension join-backs onto the materialized view.
- **Automatic zone maps & seven coarse-grained persistent data skipping index types.** Every columnar table automatically tracks hierarchical min/max bounds for range and Top-N pruning, and optional coarse-grained skipping indexes (`minmax`/`brin`, `minmax_multi`, `imprint`, `set`, `bloom_filter`, `ngrambf`, `tokenbf`) — persisted on disk keyed by each page's immutable `(page, checkpoint)` write epoch with configurable `WITH (granularity = N)` / `pages_per_range = N` — prune wide-table scans (including leading-wildcard `LIKE '%substring%'` and `ILIKE`) from the very first cold query after restart with **zero OLTP write slowdown**.

```sql
-- Maintained incrementally on every write; base-table queries rewrite onto it automatically
CREATE MATERIALIZED VIEW mv_orders_daily
WITH (refresh = 'fast_on_statement', query_rewrite = true) AS
SELECT order_date, region_id, status, COUNT(*) AS n, SUM(amount) AS total
FROM orders
GROUP BY order_date, region_id, status;

-- Prunes non-matching blocks for leading-wildcard substring searches (zero write amplification)
CREATE SKIPPING INDEX ix_hits_url ON hits (url) USING ngrambf(3, 2048, 3);
```

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexdb-mv-skip-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexdb-mv-skip-light.svg">
  <img alt="LexDB incremental materialized view FAST updates vs PostgreSQL 18 REFRESH and MV/skipping index query speedups" src="lexell/docs/charts/lexdb-mv-skip-light.svg">
</picture>

See [Materialized views](lexell/docs/lexdb/materialized-views.md), [Data skipping indexes](lexell/docs/lexdb/skipping-indexes.md), and the ClickBench / 1M-row benchmarks in [Unlocking even more performance](#unlocking-even-more-performance) below.

### 4. Row pattern recognition with `MATCH_RECOGNIZE`

SQL:2016 `MATCH_RECOGNIZE` lets you run regular-expression pattern matching directly over ordered sequences of rows — finding user sessions, V-shaped price reversals, gaps and islands, consecutive failure streaks, or fraud patterns in a single declarative query (`PARTITION BY`, `ORDER BY`, `PATTERN`, `DEFINE`, `MEASURES`, `SUBSET`, `PERMUTE`, `AFTER MATCH SKIP`).

PostgreSQL 18 and SQL Server 2022/2025 have no `MATCH_RECOGNIZE`; LexDB supports it across **all three doors** (PostgreSQL, SQL Server, and Oracle):

```sql
SELECT usr, sid, n, t0, t1
FROM events MATCH_RECOGNIZE (
  PARTITION BY usr ORDER BY ts
  MEASURES match_number() AS sid, count(*) AS n, first(ts) AS t0, last(ts) AS t1
  PATTERN (strt cont*)
  DEFINE cont AS ts - prev(ts) <= 10
) AS m;
```

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexdb-match-recognize-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexdb-match-recognize-light.svg">
  <img alt="SQL:2016 MATCH_RECOGNIZE V-shaped price reversal and sessionization pattern matching" src="lexell/docs/charts/lexdb-match-recognize-light.svg">
</picture>

See [MATCH_RECOGNIZE (PostgreSQL)](lexell/docs/lexdb/sql/postgresql/match-recognize.md), [MATCH_RECOGNIZE (SQL Server)](lexell/docs/lexdb/sql/tsql/match-recognize.md), and [MATCH_RECOGNIZE (Oracle)](lexell/docs/lexdb/sql/oracle/match-recognize.md).

### 5. SQL:2023 Property Graphs (`CREATE PROPERTY GRAPH`, `GRAPH_TABLE` & `ANY SHORTEST`)

Define property graphs directly over your existing relational tables using the single SQL:2023 standard across **all three doors** (PostgreSQL, SQL Server, and Oracle) — with zero data duplication, no separate graph database or ETL sync lag, and full ACID / MVCC transactional consistency. Query multi-hop traversals, cyclic patterns, label expressions, and bounded or unbounded **`ANY SHORTEST`** paths right alongside standard SQL joins, aggregations, and CTEs:

```sql
SELECT count(*), sum(hops)
FROM GRAPH_TABLE (social
  MATCH p = ANY SHORTEST (a IS person WHERE a.id = 42)
        -[k IS knows]->+(b IS person WHERE b.city = 'city_JP_3')
  COLUMNS (path_length(p) AS hops)
);
```

```mermaid
flowchart LR
    rel["Relational Tables<br/>person(id, city)<br/>knows(src, dst)"] -->|"CREATE PROPERTY GRAPH"| traversal

    subgraph traversal["ANY SHORTEST Path Match (zero ETL)"]
        p42(("person 42")) -->|"knows"| p108(("person 108"))
        p108 -->|"knows"| p731(("person 731<br/>city_JP_3"))
        p42 -.->|"knows"| p55(("person 55"))
    end

    classDef cSlate fill:#334155,stroke:#1e293b,color:#ffffff
    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cPurple fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    classDef cMuted fill:#64748b,stroke:#475569,color:#ffffff
    class rel cSlate
    class p42 cBlue
    class p108 cPurple
    class p731 cGreen
    class p55 cMuted
    style traversal fill:none,stroke:#6d28d9,stroke-width:2px
```

Under the hood, LexDB executes `GRAPH_TABLE` patterns natively with FK-verified vertex-table elimination, join flattening, direct-indexed and 64-bit composite integer hash joins, weighted count-only pipelines, cold bidirectional index-only BFS, and an MVCC-safe cached CSR engine. See **[Property graphs in LexDB](lexell/docs/lexdb/property-graphs.md)**.

### 6. Database forks in a millisecond, for fast integration tests

A LexDB server holds many databases, and any of them can be **forked**: a new database that starts as an exact copy
and then changes on its own. A fork shares its source's pages until either side writes, so it takes about a
millisecond however large the source — a 100,000-row fixture forks in 0.7 ms against the 278 ms it took to load —
and the source may be in use while it is made. Each door has its own statement for it (PostgreSQL's
`CREATE DATABASE f TEMPLATE src`, SQL Server's `AS COPY OF` and `AS SNAPSHOT OF`, Oracle's `SNAPSHOT COPY`), plus:

- `ALTER DATABASE f RESET` puts a fork back to its fork point in 2 ms, **with its sessions still connected**, so an
  application server under test keeps its connection pool between tests;
- `CREATE TEMPORARY DATABASE` and `SELECT lexdb_fork('fixture', true)` make a fork that goes when the session that
  made it ends, even when the test runner is killed.

See [Databases, forks and test databases](lexell/docs/lexdb/databases.md).

### 7. Compressed tables in every dialect, for history and log data

A compressed table keeps two to three pages' worth of rows in each 4 KiB page: its leaves are encoded a column at a
time, as every LexDB table is, then packed with zstd and a dictionary LexDB trains on the table's own rows. TPC-H's
`lineitem` takes **6.0× less disk than in PostgreSQL 18.6** and half as much as an uncompressed LexDB table, and it
stays a normal table: every query, index, constraint, transaction, replica and fork works unchanged, scans from memory
are faster (its leaves hold more rows), and a lookup by key still reads one page. Each door turns it on in its own
words:

```sql
CREATE TABLE events_2025 (id bigint PRIMARY KEY, kind text, note text) USING compressed;          -- PostgreSQL
CREATE TABLE dbo.audit (id int PRIMARY KEY, msg nvarchar(200)) WITH (DATA_COMPRESSION = PAGE);    -- SQL Server
CREATE TABLE audit_trail (id NUMBER PRIMARY KEY, msg VARCHAR2(200)) ROW STORE COMPRESS ADVANCED;  -- Oracle
```

`ALTER TABLE ... SET ACCESS METHOD`, `REBUILD` and `MOVE` compress a table that already has rows. What it costs: a
scan of a table not yet in memory unpacks its pages, and a checkpoint that writes changed leaves compresses them
again, so both take longer than for a plain table.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexdb-compression-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexdb-compression-light.svg">
  <img alt="TPC-H lineitem on disk: PostgreSQL 18.6 1,057 MB, LexDB 346 MB, LexDB compressed 207 MB, with the table's dictionary 175 MB" src="lexell/docs/charts/lexdb-compression-light.svg">
</picture>

See [Compressed tables](lexell/docs/lexdb/compression.md).

### 8. Slice archiving & Apache Parquet — instead of declarative partitioning

LexDB deliberately does not ship declarative partitioning (`PARTITION BY`, `ATTACH`/`DETACH PARTITION`). Picking a rigid partition key up front complicates schemas, indexes, and the planner — and every real partitioning job has a cleaner, open-format alternative on ordinary tables:

- **Scan pruning:** automatic columnar zone maps and coarse [skipping indexes](lexell/docs/lexdb/skipping-indexes.md) prune irrelevant blocks without partition routing.
- **Fast bulk drop + OS space reclamation:** `OP_DELRANGE` drops contiguous primary-key ranges in O(log N), and `FALLOC_FL_PUNCH_HOLE` returns retired freed pages in `data.lxdb` to the OS automatically on `CHECKPOINT` (**−50.4% OS disk blocks in 15.3 ms**).
- **Archive + drop in one snapshot:** `ARCHIVE TABLE ... WITH (delete = true)` exports any `WHERE` slice to standard ZSTD Apache Parquet and purges it via `OP_DELRANGE` atomically at **1.85M rows/s** (**540.6 ms** for 1M rows at fixed 3.8 GHz) — or stream client-side with zero server config via `COPY ... WITH (FORMAT parquet)`.
- **Query cold archives without restoring:** `read_parquet(...)` (with column & row-group min/max pruning — **36.4 ms** for a pruned 1-week slice out of 1M rows) and `UNION ALL` combine live and archived rows directly, alongside `parquet_metadata(...)` for footer inspection.
- **Schema-evolution-safe restore (or 1 ms fork inspection):** `RESTORE TABLE` maps columns by name (filling `DEFAULT`/`NULL` for added columns, skipping dropped columns, coercing widened types, optional `on_conflict = 'nothing'`), and restores 1M rows into an evolved 1 ms copy-on-write fork at **299k rows/s** without touching production.

```sql
-- Archive + purge in one MVCC snapshot, then return freed OS blocks
ARCHIVE TABLE metrics WHERE ts < '2025-07-01'
  TO '2025_h1.parquet' WITH (delete = true);
CHECKPOINT;

-- Query cold Parquet directly (column & row-group pruned)
SELECT count(*), avg(temp) FROM read_parquet('2025_h1.parquet')
  WHERE ts >= '2025-03-01' AND ts < '2025-03-08';

-- Restore into an evolved 1 ms fork without touching production
CREATE DATABASE inspect_fork TEMPLATE lexdb;
\c inspect_fork
ALTER TABLE metrics ADD COLUMN region text DEFAULT 'us-east';
RESTORE TABLE metrics FROM '2025_h1.parquet' WITH (batch_rows = 200000);
```

See [Slice archiving & Parquet](lexell/docs/lexdb/archiving.md).

---

## Performance out of the box

All comparisons below are measured apples-to-apples against **PostgreSQL 18.6** on the same machine (AMD Ryzen 7 8745HS, Linux 7.2, fixed 3.8 GHz clock via `cpu-boost off`, pinned to 4 physical cores, both servers durable with `fsync` and `synchronous_commit` on). Full query-by-query tables, methodology, and reproduction steps are in the [LexDB performance report](lexell/docs/lexdb/performance.md).

### 1. OLTP writes and read scaling

On durable transactional writes, LexDB's lock-free `io_uring` event loop with group commit sustains **2.69–2.79×** PostgreSQL's update throughput with sub-millisecond commit latency. Because a single LexDB process runs SQL on one thread, scaling read concurrency works by launching shared-nothing read replicas (`--replicas 3` on 4 cores — the same 4-core budget as PostgreSQL):

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexdb-oltp-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexdb-oltp-light.svg">
  <img alt="LexDB vs PostgreSQL 18.6 durable OLTP updates and 3-replica point selects at fixed 3.8 GHz" src="lexell/docs/charts/lexdb-oltp-light.svg">
</picture>

| OLTP workload (1M rows, 3.8 GHz) | LexDB | PostgreSQL 18 | Takeaway |
|---|---:|---:|---|
| **Durable updates** (`pgbench`, 1–32 clients) | **4.06k / 17.6k / 65.2k/s** | 1.50k / 6.54k / 23.4k/s | **2.69–2.79× faster**; commit latency **0.41 ms** median / **2.39–2.41 ms** p99 |
| **Durable updates** (`sysbench`, non-indexed / indexed, 32t) | **56.6k/s** / **31.7k/s** | 23.0k/s / 21.0k/s | **2.46–3.25× faster** non-indexed; **1.51–2.81× faster** indexed |
| **Point selects** (1 client, `pgbench` / `sysbench`) | **81.6k/s** / **72.7k/s** | 64.3k/s / 65.1k/s | **1.27×** (`pgbench`) / **1.12×** (`sysbench`) faster (`0.01 ms` p95) |
| **Point selects — 3 read replicas** (32 clients, 4 cores) | **470–472k/s** (`pgbench`) / **424.7k/s** (`sysbench`) | 325.1k/s / 334.1k/s (4 cores) | **1.45×** (`pgbench`, half the CPU/op); **1.27×** (`sysbench`, 41% less CPU) |
| **Mixed load** (replica selects + master writes, 4 cores) | **348.6–372.4k/s** reads + **16.2k/s** writes | — | Replica lag stays at **0.18–0.19 ms** median, **1.13–1.84 ms** p99 |

### 2. OLAP analytics and bulk loads

With **no materialized views and no explicit skipping indexes**, LexDB's AVX2-vectorized columnar pipeline — parallelizing large scans, hash-join probes, and aggregations across the same 4-core budget as PostgreSQL via **Worker Cells** (with isolated private heaps and hardware memory-protection keys) while keeping small tables and low-compute scans single-threaded — beats 4-process PostgreSQL across every analytical suite and bulk load (`TPC-H SF1` and `ClickBench 1M` refreshed on 25 December 2026 on `main` at `67b28504` using Worker Cells; `35 Analytic Queries` retains the historical legacy-pool measurement):

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexdb-olap-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexdb-olap-light.svg">
  <img alt="LexDB vs PostgreSQL 18.6 warm and true disk-cold analytical benchmark wall times at fixed 3.8 GHz" src="lexell/docs/charts/lexdb-olap-light.svg">
</picture>

| OLAP & load workload (3.8 GHz) | LexDB | PostgreSQL 18 | Takeaway |
|---|---:|---:|---|
| **TPC-H SF1** (22 queries, 4 cores via Worker Cells) | **4.51 s** *(7.79 s CPU)* | 8.93 s (4 proc) *(15.21 s 1c CPU)* | **1.98× faster** than 4-process PG overall (`0.59×` geomean, 15/22 faster; `q1` **183 ms** — **4.71×**, `q6` **106 ms** — **1.95×**, `q9` **315 ms** — **2.41×**, `q18` **90 ms** — **33.3×**); **1.95× less total CPU** |
| **ClickBench 1M** (43 queries, 105 cols, 4 cores via Worker Cells) | **4.96 s** *(9.49 s CPU)* | 11.47 s (4 proc) *(23.17 s 1c CPU)* | **2.31× faster** than 4-process PG (**42/43** faster, `0.52×` geomean, no MVs); **2.44× less total CPU** (`0.35×` geomean) |
| **35 Analytic Queries** (1M rows, historical legacy pool) | **0.36× CPU / 0.61× wall** | 1 core / 4 proc | **2.76× less total CPU** than 1-core PG (**35/35** ahead of PG1 on wall); **1.64× faster** geomean wall time than 4-process PG (**31/35** level or ahead, summed **3,401** vs 4,858 ms) |
| **JSONBench 1M** (5 queries over one `JSONB` column, LexDB on 1 core) | **0.84 s** wall | 1.98 s (4 proc) / 2.28 s (1 core) | **2.37× faster** than 4-process PG, **2.73×** than 1-core PG; **5/5** queries ahead of both ([JSON](#3-json)) |
| **JSONBench 10M** (the same, 10M documents) | **9.33 s** wall | 16.36 s (4 proc) / 23.37 s (1 core) | **1.75× faster** than 4-process PG, **2.51×** than 1-core PG; 4/5 ahead of 4-process PG (Q3 **4.53 vs 3.48 s**, PG parallel) |
| **Selective star-schema joins** (1M fact rows, 6 patterns, 1 core) | **1.63–90.35 ms** | 0.24–76.49 ms (1 core) / 0.24–49.64 ms (4 proc) | `J6` **1.63 ms** (**15.2×** PG4), `J5` **46.65 ms** (**1.17×** PG1); `J1`/`J2`/`J4` at `49.4–83.0 ms` under `2ed41259` |
| **Bulk `\copy` loads** (5 cases, 1M–10M rows) | **0.37–3.53 s** | 0.71–7.64 s | **1.36–2.41× faster** on every workload (`215–2,097 MB` peak RSS) |

### 3. JSON

Two kinds of JSON work, both against PostgreSQL 18.6 with the same schema, the same indexes and the same SQL on both
sides, every answer checked against PostgreSQL's:

- **Reading JSON:** ClickHouse's [JSONBench](lexell/bench/jsonbench/README.md), Bluesky events in one `JSONB` column with
  JSONBench's own PostgreSQL DDL (one five-part expression index, which both servers use: the `EXPLAIN ANALYZE` plans
  are kept with the results) and its five analytical queries, at 1M and 10M documents. LexDB runs on one core; it reads
  an expression index's entries alone where every path a query needs is in it, which PostgreSQL cannot do.
- **Writing JSON:** [JSON output](lexell/bench/jsonout/README.md), ten queries that build documents from TPC-H SF1's
  tables the way GraphQL and REST layers do (`to_json` of rows, `json_build_object`, nested `json_agg` in lateral
  joins), each as an API page and as a bulk export. Every result is PostgreSQL's byte for byte.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexdb-jsonbench-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexdb-jsonbench-light.svg">
  <img alt="JSONBench totals at 1M and 10M documents, warm and disk-cold: LexDB, LexDB compressed, PostgreSQL 18.6 on 1 core and 4 processes" src="lexell/docs/charts/lexdb-jsonbench-light.svg">
</picture>

| JSONBench (5 queries, seconds) | LexDB | LexDB compressed | PostgreSQL 1 core | PostgreSQL 4 proc | Takeaway |
|---|---:|---:|---:|---:|---|
| **1M warm** | **0.84** | **0.77** | 2.28 | 1.98 | **2.37×** faster than 4-process PG (**2.55×** compressed), 5/5 queries ahead |
| **10M warm** | **9.33** | **8.43** | 23.37 | 16.36 | **1.75×** (**1.94×** compressed); Q3 trails PG's 4 processes (4.53 vs 3.48 s) |
| **1M disk-cold** | **3.20** | **2.23** | 21.56 | 21.21 | **6.62×** (**9.50×** compressed): Q2 reads its index alone, **0.22 vs 6.24 s** |
| **10M disk-cold** | **32.69** | **24.10** | 218.53 | 179.02 | **5.48×** (**7.43×** compressed) |
| table + index (`pg_total_relation_size`), 1M / 10M | 0.59 / 6.07 GB | **0.18 / 2.35 GB** | 0.73 / 7.40 GB | | a [compressed table](lexell/docs/lexdb/compression.md) holds JSONBench's documents in **a quarter to a third** of PostgreSQL's space (its `COMPRESSION lz4` included) |

A compressed table is faster as well as smaller here: its leaves hold more documents each, so the row fetches of Q3–Q5
read fewer pages. It loads 1M documents faster (19.4 s against 33.6 s) and 10M a little slower (297 s against 267 s;
PostgreSQL 119 s). All JSON validation, path scanning, scalar extraction, containment (`@>`), and serialization delegate
to Lexell's pure-Lexell AVX2 standard library (`lib/json`), so unindexed `jsonb @>` containment over 1M documents runs
in place without parsing into a DOM (**177.4 ms** vs PostgreSQL's 183.9 ms baseline on 1 core, down 18.4× from 3.27 s).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexdb-jsonout-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexdb-jsonout-light.svg">
  <img alt="JSON output over TPC-H SF1: per-query wall times of LexDB and PostgreSQL 18.6 for API pages and bulk exports" src="lexell/docs/charts/lexdb-jsonout-light.svg">
</picture>

Building JSON, LexDB is ahead of PostgreSQL on **9 of the 10 queries** (**0.51×** its time, geometric mean — **1.96× faster** and **2.94× less CPU**):
pages of rows, objects and nested arrays **1.3–2.6×** faster, bulk exports of rows and objects **4.0–5.0×** faster (`q2`
**89.2 vs 450.2 ms**, `q4` **167.5 vs 683.0 ms**), a month's orders with their lines **1.32×** (`166.0 vs 219.8 ms`), and
a two-level nested customer→order→line export matching PostgreSQL (`736.9 vs 726.5 ms`). JSON objects are written a batch
at a time from typed batch columns through `lib/json`'s reusable AVX2 `ByteWriter`, and a lateral `json_agg` runs once per
batch of parent rows (their keys looked up together and grouped), not once per parent. One array of 150,000 rows (`q10`,
`json_agg` over a sort) is 1.11× slower (`188.4 vs 169.1 ms`).

### 4. Property graphs (SQL/PGQ)

Measured single-core / single-thread (`cpu-boost off`, 3.8 GHz) with 100% exact result parity across relational and dedicated graph engines:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexdb-graph-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexdb-graph-light.svg">
  <img alt="LexDB SQL:2023 property graphs vs PostgreSQL 18, DuckPGQ, Kuzu, and Neo4j at fixed 3.8 GHz" src="lexell/docs/charts/lexdb-graph-light.svg">
</picture>

| Graph benchmark (1 core / 1 thread) | LexDB | PostgreSQL 18 | DuckDB 2.0 + DuckPGQ | Kùzu 0.11 | Neo4j 5.26 CE |
|---|---:|---:|---:|---:|---:|
| **Social-graph suite** (11 queries, 100k vertices / 1.1M edges, incl. `ANY SHORTEST`) | **0.45 s** | 5.66 s | 0.96 s | 1.37 s | — |
| **LDBC LSQB SF0.1** (9 queries, 432k vertices / 2.1M edges) | **0.45 s** | 3.93 s *(8/9, Q9 timeout)* | **0.24 s** *(+PK/FK)* | 3.95 s | 7.60 s |
| **LDBC LSQB SF1** (9 queries, 4.0M vertices / 22.2M edges) | **7.13 s** | 98.1 s *(8/9, Q9 timeout)* | **4.56 s** *(+PK/FK)* | 105.0 s | 156.0 s |

On the **11-query social-graph suite** (local traversals, triangles, and shortest paths), LexDB is the **fastest of all four engines** (`451.2 ms` total — **2.13× faster than DuckPGQ**, **3.03× faster than Kùzu**, **12.55× faster than PG1**; `0.41 ms` warm / `1.58 ms` first-run cold 5-hop shortest path, `199.7 ms` 1M-edge triangles; geomean **8.09×** vs PG1, **3.18×** vs DuckPGQ, **6.08×** vs Kùzu). On **LDBC LSQB** (pure full-graph analytical pattern counting), in-memory DuckDB 2.0 + DuckPGQ (with matching `PRIMARY KEY` / `FOREIGN KEY` constraints) leads overall, while LexDB is **#2 overall and #1 among disk-backed transactional & graph databases** (`7.13 s` at SF1), beating PostgreSQL 18 (**9.27×** geomean on completed queries), Kùzu (**4.52×** geomean, **14.72×** total), and Neo4j Community (**17.89×** geomean, **21.88×** total), and ranking **#1 fastest of all five engines** at SF1 on both `Q6` (`97.3 ms` — **5.84× faster than DuckPGQ+FK**) and `Q9` (`1,359.0 ms` vs DuckPGQ+FK's `1,408.5 ms`). See **[Property graphs in LexDB](lexell/docs/lexdb/property-graphs.md)** for full query-by-query tables and methodology.

### 5. True disk-cold NVMe benchmarks (`drop_caches=3`)

To isolate true disk-cold NVMe I/O (`btrfs` over LUKS), each server was stopped, `sync` + `echo 3 > /proc/sys/vm/drop_caches` was run, and a fresh server started before **every** single query trial (median of 3 cold runs at fixed 3.8 GHz, `cpu-boost off`, pinned identically to the warm runs):

| Cold suite (OS cache flushed per trial) | LexDB (warm → cold) | PostgreSQL 18 cold | LexDB / PG cold | Highlights |
|---|---:|---:|---:|---|
| **TPC-H SF1** (22 queries, 4c vs 4p) | `4.51 s` → **13.53 s** *(cold: legacy pool)* | 39.86 s *(baseline)* | **0.34×** (**2.95× faster**) | `q20` **362.5 ms**, `q17` **157.1 ms**, `q18` **469.5 ms** (vs `5,943.7 / 1,562.2 / 3,890.0 ms` PG4 baseline) |
| **ClickBench 1M** (43 queries, 4c vs 4p) | `4.96 s` → **19.83 s** *(cold: legacy pool)* | 21.83 s *(baseline)* | **0.91×** (**1.10× faster**) | Parallel 1–2 MiB slab `io_uring` read-ahead + lazy `cdir`: `q9` **445.9 ms**, `q28` **487.5 ms**, `q32` **514.5 ms** |
| **ClickBench + 3 skipping indexes** (`q19`–`q23`, 4c) | `361.6–575.0 ms` *(no index, cold)* → `284.8–1,635.5 ms` | — | — | First-query cold times (`q19` **284.8 ms**, `q22` **1,184.0 ms**, `q20`/`q21`/`q23` **1,598–1,635 ms**); see `2ed41259` regression note below |
| **Social Graph 11q** (`G1`–`G11`, 1c) | `451.2 ms` → **841.7 ms** | 8,150.6 ms *(baseline)* | **0.10×** (**9.68× faster**) | `G10` **21.8 vs 1,404.4 ms** (**64.4×**), `G11` **63.7 vs 1,662.5 ms** (**26.1×**), `G9` **247.6 vs 2,279.1 ms** (**9.2×**) |
| **JSONBench 1M / 10M** (5 queries, LexDB 1c vs 4p) | `0.84 s` → **3.20 s** / `9.33 s` → **32.69 s** | 21.21 s / 179.02 s | **0.15× / 0.18×** (**6.62× / 5.48× faster**, **5/5** both) | Q2 reads its index alone: **0.22 vs 6.24 s** (1M), **2.68 vs 65.72 s** (10M); compressed: **2.23 s / 24.10 s** |

See [True disk-cold benchmarks](lexell/docs/lexdb/performance.md#true-disk-cold-benchmarks-drop_caches3) for details.

**Where PostgreSQL is ahead today:** Multi-threaded reads against a single LexDB process (before adding replicas) and multi-statement read-write transaction blocks under high concurrency.

---

## Unlocking even more performance

Out-of-the-box speed is only half the story. Two built-in features let you turn multi-hundred-millisecond analytical scans into sub-millisecond lookups — without changing application code or slowing down OLTP writes.

### Incremental materialized views & transparent query rewrite

In most databases, materialized views are static snapshots that require expensive full refreshes and require rewriting every query to name the view. LexDB removes both limits:

1. **Sub-millisecond incremental maintenance (`FAST`).** Inserts, updates, deletes, and bulk loads update only the affected summary rows automatically — typically in **under 1 ms** instead of rescanning millions of rows. High-contention hot keys can use sharded append-only delta trees (`ON QUERY COMPUTATION`) to sustain **23,367 durable commits/s** across 16 concurrent writers with zero serialization conflicts.
2. **Transparent query rewrite (`ENABLE QUERY REWRITE`).** Your application keeps querying the base tables as usual. When the planner sees that a fresh materialized view already holds the answer (or can be rolled up, filtered, date-truncated, or joined to a dimension table to produce it), it rewrites the query onto the view automatically.

It also supports **cascading multi-level rollup DAGs** and **composable HyperLogLog++ / t-digest sketches** for incremental approximate distinct counts and percentiles.

| Benchmark (1M rows, 3.8 GHz) | Without MVs | With MVs (unmodified queries) | Live write cost |
|---|---:|---:|---|
| **ClickBench 1M** (43 queries, +8 general MVs) | 4.96 s | 21 of 43 queries transparently rewritten to **0.43–84.36 ms** (geomean `0.022×` rewritten / `0.103×` all 43 vs PG4) | 1 / 100 new rows updating all 8 MVs live: **4.16 / 9.65 ms** |
| **35 Analytic Queries** (+4 general MVs) | geomean `0.37×` PG1 / `0.61×` PG4 | 9 aggregate & join queries drop to **3–4 ms** (geomean **`0.19×` PG1 / `0.32×` PG4**) | 1 / 100 / 1,000 new rows updating all 4 MVs live: **4.53 / 6.89 / 24.78 ms** vs PG `REFRESH` **691 / 236 ms** |
| **Grouped / Sketch / 3-level DAG** | 8.74 ms grouped / 219.5 ms sketch | **0.21 ms** (42×) / **0.52 ms** (422×) / **0.07 ms** | 1-row `FAST` update: **0.47–0.83 ms** vs PG `REFRESH` **61–416 ms** (**73–884× faster**) |

Read the user guide: **[Materialized views and transparent query rewrite](lexell/docs/lexdb/materialized-views.md)**.

### Automatic zone maps & data skipping indexes

A regular B+tree index is great for exact key lookups, but indexing five or ten text and analytics columns on a wide table bloats storage and slows down writes. LexDB solves this in two layers:

1. **Always-on automatic zone maps & hash-join runtime filters.** Every columnar table tracks min/max bounds hierarchically inside its B+tree automatically — pruning irrelevant blocks for range filters, dynamic `ORDER BY ... LIMIT` queries (`sort_lim` runs in **7 ms** vs 41–115 ms), and selective hash joins (pushing build-side MinMax bounds, small `IN` sets, and register-blocked L1 Bloom filters into probe scans — reaching **1.63 ms** on `J6` vs **24.73 ms** PG4 (**15.2×**), though `J1`–`J4` currently regress to **49.4–90.3 ms** under the post-`2ed41259` skipping-index change).
2. **Optional coarse-grained persistent data skipping indexes.** Add compact persisted block-range summaries (`minmax`/`brin`, `minmax_multi`, `imprint`, `set`, `bloom_filter`, `ngrambf`, or `tokenbf`, with tunable `granularity` / `pages_per_range`) on columns you filter or join on — including selective point lookups, outlier-tolerant ranges, and text searches. *Regression note:* commit `2ed41259` introduced a bug in `scanLeavesSkipIn` that skips internal-node summary epoch updates when a node is only partially pruned, causing `recordLeaf` to re-summarize non-skipped leaves on every query; on ClickBench 1M (`cb-skip`), `q19`–`q23` currently measure **212.2–2,819.1 ms** warm (**284.8–1,635.5 ms** cold) against **67.6–83.7 ms** without skipping indexes. See [Skipping indexes benchmark details](lexell/docs/lexdb/performance.md#optional-data-skipping-indexes-on-clickbench-1m).

Read the user guide: **[Data skipping indexes](lexell/docs/lexdb/skipping-indexes.md)**.

---

## Try it in 30 seconds

On Linux x86-64-v3 (requires GCC for the initial compiler bootstrap):

```sh
# 1. Build the Lexell compiler and the single-binary lexdb executable
lexell/compiler/build.sh
lexell/compiler/out/lxlc lexell/cmd/lexdb.lxl -O -o lexdb

# 2. Start LexDB with PostgreSQL, SQL Server, and Oracle doors (add --replicas 3 to scale reads)
./lexdb ./data 127.0.0.1:5433 --tds 127.0.0.1:1433 --tns 127.0.0.1:1521

# 3. Connect with psql, sqlcmd, or SQLcl
psql -h 127.0.0.1 -p 5433 -U postgres lexdb
```

---

## Where to go next

| Page | What it covers |
|---|---|
| [Quick start](lexell/docs/lexdb/quickstart.md) | Step-by-step walkthrough using one table from PostgreSQL, SQL Server, and Oracle clients. |
| [Driver & ORM compatibility](lexell/docs/lexdb/compatibility.md) | Verified matrix and reproducible test suite across SQLAlchemy, Alembic, Django, Entity Framework Core, psycopg, asyncpg, pymssql, oracledb, ODP.NET, and Knex on all three doors. |
| [LexDB performance report](lexell/docs/lexdb/performance.md) | Full query-by-query TPC-H, ClickBench, 35 analytic, OLTP (`pgbench`/`sysbench`), materialized view, and bulk load numbers against PostgreSQL 18. |
| [Materialized views](lexell/docs/lexdb/materialized-views.md) | Incremental `FAST` updates, transparent query rewrite, real-time delta merging, sketches, and cascading DAGs. |
| [Data skipping indexes](lexell/docs/lexdb/skipping-indexes.md) | When to use `minmax`/`brin`, `minmax_multi`, `imprint`, `set`, `bloom_filter`, `ngrambf`, and `tokenbf` — plus `granularity` / `pages_per_range` and cold-restart persistence. |
| [Compressed tables](lexell/docs/lexdb/compression.md) | `USING compressed`, `DATA_COMPRESSION = PAGE` and `ROW STORE COMPRESS`: what they save, what they cost, and the table's dictionary. |
| [Read replicas](lexell/docs/lexdb/replicas.md) | Scaling reads across cores, per-door read-only routing, and `WAIT FOR LSN`. |
| [Assertions](lexell/docs/lexdb/assertions.md) | SQL-standard `CREATE ASSERTION` enforced across PostgreSQL, SQL Server, and Oracle doors. |
| [SELECT ... WAIT](lexell/docs/lexdb/sql/postgresql/select-wait.md) & [MATCH_RECOGNIZE](lexell/docs/lexdb/sql/postgresql/match-recognize.md) | Transactional event streams (`WAIT n SECONDS`) and SQL:2016 row pattern recognition. |
| [Bulk loading](lexell/docs/lexdb/bulk-load.md), [PostgreSQL `pg_dump`/`pg_restore`](lexell/docs/lexdb/pg-restore.md) & [SQL Server migration (`lexmigrate`)](lexell/docs/lexdb/migrate-mssql.md) | Fast `COPY`/bcp/array DML loading, restoring PostgreSQL backups (`-Fp`, `-Fc`, `-Ft`, `-Fd`), and native TDS live migration & zstd dump/restore from SQL Server. |
| [Full LexDB documentation](lexell/docs/lexdb/README.md) | Architecture, transactions, security, bulk loading, property graphs, and complete SQL references for all three doors. |
| [Internals & benchmark history](lexell/design/lexdb.md) | Storage engine internals ([lexdb.md](lexell/design/lexdb.md)) and the full historical benchmark log ([lexdb-benchmarks.md](lexell/design/lexdb-benchmarks.md)). |
