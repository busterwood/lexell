# lexdb: a small SQL database server

Status: the decisions in section 0 are the user's (2026-11-09). Stages D0 to
D3, the read-only snapshots of 4.5, and D4's secondary indexes and joins
are built (2026-11-09, branch `lexdb`); section 9 records how, with what differs from this design and
the measurements. Section 3's measurements were taken on the development
machine, through WSL2's virtual disk.

Testing and hardening: [lexdb-testing.md](lexdb-testing.md) gives how lexdb is
tested at each layer (storage, engine, the three doors, real clients, fuzzing,
PostgreSQL's own regression suite), what a client cannot do to the server, and
what the PostgreSQL door supports and does not.

## 0. Decisions

2026-11-09:

- **On disk, not in memory.** The database lives on disk, and memory holds
  only a cache. RAM has become too expensive to assume that the working data
  fits in it.
- **SSDs and NVMe only.** No optimization for spinning disks: no layout for
  sequential locality, no seek scheduling, no read-ahead heuristics.
- **Consumer NVMe first; enterprise drives later.** A consumer drive has no
  power-loss protection, so a flush costs about a millisecond (section 3).
  Defaults and benchmarks are chosen for that. Enterprise drives, which flush
  in tens of microseconds, should only change defaults, never the design.
- **The Postgres wire protocol, and only that for now.** Existing clients,
  including Lexell's own `pgwire`, connect unchanged. Whether to emulate
  enough of `pg_catalog` for `psql`'s `\d` commands is decided later.
- **The name is lexdb.** The server is `cmd/lexdb.lxl`, and its modules are
  `cmd/lexdb_*.lxl`, the same layout as the jq port. If it outgrows `cmd/`,
  it moves to a directory of its own.
- **File I/O starts on the existing helper pool.** io_uring is added behind
  the same park/wake interface when a measurement shows the pool is the
  limit. The concurrency note already says io_uring comes "later if file
  I/O needs it", and a database is that case.
- **Two isolation levels, both in the plan.** Read-write transactions are
  serializable (4.4), the default and the only level for writes; there is no
  read-write snapshot isolation, which allows write skew. Read-only
  transactions are snapshots (4.5): every statement sees the database as of
  the start, for a page built from several queries on one connection. Both
  are built (section 9). (2026-11-30: READ COMMITTED is built too and is
  the default in every door, as PostgreSQL's, SQL Server's and Oracle's;
  constraint checks keep their reads to the commit's check: design note in
  docs/lexdb/transactions.md, tests exec_readcommitted, tds_isolation,
  tns_isolation.)
- **A cost-based optimizer, the rules kept behind a setting.** The planner's
  rules (4.8) gave predictable plans, and the user decided (2026-11-09) to
  leave costs for now. Later that month the optimizer was built on branch
  `exp/optimizer` and merged: `ANALYZE` statistics (row and distinct
  counts, common values, SQLite stat4-style samples), estimates choosing
  paths, plans kept per parameter value, the join order by measured costs
  (exhaustive to 8 tables, SQLite's N-best search to 24) choosing between
  lookups per row and hash joins, an index-to-scan switch at run time. The rules are still there, the planner
  when there are no statistics for a choice and all of it with `SET
  lexdb_planner = rules`. Its design, measurements and reviews are
  `design/lexdb-optimizer.md` (sections 19 to 40; code comments cite them as
  "optimizer N").

## 1. Recommendation

Classic engines carry three subsystems that make up much of their size:
ARIES-style recovery, a lock manager, and a buffer pool with latches and
pins. They need them because of three assumptions:

1. many threads share pages;
2. pages are updated in place, on drives that can leave a page half written
   (torn) when power fails;
3. uncommitted data may be written to disk (ARIES's "steal").

This design drops all three:

1. **One thread runs everything.** Transactions are coroutines that park on
   I/O, as in [concurrency.md](concurrency.md). The commit step cannot park,
   so no other task can run inside it. That gives the same guarantee as a
   `Shared.with` block.
2. **Copy-on-write pages.** A page that a durable checkpoint refers to is
   never overwritten. A torn write can therefore never damage a page that is
   in use.
3. **No steal.** A transaction keeps its writes in a private buffer until it
   commits, so pages only ever hold committed data.

What remains is small:

- a log of committed row changes, with group commit at the end of each
  event-loop turn;
- a checkpoint that writes changed pages to new locations and then switches
  one of two meta pages;
- a version check on B+tree leaf pages at commit, which gives serializable
  isolation, phantoms included.

There is no undo pass, no compensation log records, no full-page images, no
doublewrite buffer, no lock manager and no latches. One mechanism (section
4.5) serves both read-only snapshots and checkpoints.

A rough target is a few tens of thousands of lines of Lexell. For scale,
SQLite is about 150,000 lines of C and LMDB's core is about 10,000.

## 2. Survey

| System | What started small | What it grew, and why | What we take or leave |
|---|---|---|---|
| PostgreSQL | Berkeley POSTGRES. Its storage manager never overwrote a row, so old data could be queried ("time travel"). | Time travel was removed in the 1990s; the no-overwrite heap stayed. That is why it needs VACUUM, freezing and transaction-ID wraparound handling. A forked process per connection led to external poolers (PgBouncer). It added extensible types and index methods, a genetic join search, TOAST, and a buffer cache that duplicates the OS page cache. Well over a million lines of C. | Take the wire protocol. Leave the heap, the per-connection processes and the extensibility. |
| MySQL / InnoDB | Fast, non-transactional MyISAM for read-heavy websites. | Transactions came with a plug-in engine (InnoDB), giving two logs (binlog and redo) with an internal two-phase commit between them. InnoDB's doublewrite buffer guards against torn pages. The query cache was added for speed and removed in 8.0, because its global lock was a bottleneck. | Take the clustered primary key, and secondary indexes that store the primary key. Leave everything else. |
| SQLite | Still small, as a library: one writer, file locks, a bytecode VM (VDBE). | It isn't a server. | Take the register-based bytecode VM as the first executor. |
| LMDB | A copy-on-write B+tree with one writer and two meta pages. Readers keep an old root and never block. About 10,000 lines. | It uses `mmap` (see the next row), and each commit writes the path from changed leaves to the root plus a meta page. | Take copy-on-write pages, the two meta pages and readers on old roots. Leave `mmap`, and amortize the root-path writes over a checkpoint rather than every commit. |
| *Are You Sure You Want to Use MMAP in Your DBMS?* (Crotty, Leis and Pavlo, CIDR 2022) | — | — | For Lexell there's a stronger reason than theirs: a page fault blocks the only thread, and a coroutine cannot park on a fault. One cold page would stall every connection. We keep our own cache with `O_DIRECT`. (Since 9.125 the page file goes through the kernel's page cache; the log keeps `O_DIRECT`, and the argument against mmap stands.) |
| H-Store / VoltDB; *OLTP Through the Looking Glass* (2008) | Serial execution in memory, by one thread per partition. | That paper found that buffer management, locking, latching and logging each took a large share of instructions in a conventional engine. | Take serial commit on one thread. Leave the requirement that data fit in memory. Anti-caching (DeBrabant et al., 2013) also handled cold data on disk under serial execution, by aborting and restarting the transaction. Our coroutines park instead. |
| Silo (Tu et al., SOSP 2013) | Optimistic concurrency with validation at commit. | Multi-core, with per-record latches. | Take the idea of checking B+tree node versions at commit to catch phantoms (its "node set"). With one thread, no latches are needed. |
| LeanStore, vmcache (Leis et al.) | Buffer managers that run close to in-memory speed. | Both are built for many threads. | One thread needs neither pointer swizzling nor optimistic latches. A hash table from page number to frame, plus clock eviction, is enough. |
| RocksDB and LSM trees | Fast writes. | Compaction, bloom filters and dozens of tuning options. Reads may check several levels. | Leave. A B+tree with copy-on-write checkpoints is simpler and reads in one path. |
| TigerBeetle | Single-threaded, fixed-size records, a ledger for finance. | — | Take deterministic simulation testing: the disk sits behind an interface with a simulated implementation that loses or tears writes that were never flushed (stage D0). |

## 3. The development drive, measured

Program: [bench/disk/probe.c](../bench/disk/probe.c). Run three times on
2026-11-09 (load about 0.4 to 2, AMD Ryzen 7 8745HS, WSL2, ext4 on a VHDX
virtual disk, 4 GiB test file). The first and third runs agreed. During the
second run's read tests, the host was still writing back the 4 GiB file,
and they were 5 to 10 times slower. The table shows runs 1 and 3. Latencies
are in microseconds.

| operation | p50 | p99 |
|---|---:|---:|
| 4 KiB append to a growing file, then `fdatasync` | 2,060–2,400 (run 2: 10,400) | 3,400–4,200 |
| 4 KiB `pwrite` into a preallocated file, then `fdatasync` | 900–1,000 | 1,400–2,100 |
| 64 KiB `pwrite` into a preallocated file, then `fdatasync` | 990–1,050 | 1,600–1,800 |
| 4 KiB `O_DIRECT \| O_DSYNC` `pwrite` | 910–935 | 1,700–1,750 |
| 4 KiB `O_DIRECT` random read, one at a time | 123–136 | 210–1,000 |

| 4 KiB `O_DIRECT` random reads in parallel | IOPS |
|---|---:|
| 4 threads | 25,000–27,000 |
| 16 threads | 83,000 |
| 32 threads | 103,000–128,000 |

What follows for the design:

- **A flush costs about 1 ms, whether it carries 4 KiB or 64 KiB.** So
  roughly 1,000 flushes a second is the ceiling, and group commit is
  essential: throughput is about the commits per batch times 1,000. With at
  most one flush in flight, the event loop keeps running transactions while
  the flush runs on a helper thread, and those commits join the next batch.
  The latency floor for a durable commit is one flush, about 1 ms.
- **Never grow a file at commit.** Appending to a growing file costs 2 to
  10 times as much, because ext4 must also journal the file's new size. Log
  segments are preallocated and reused.
- **The drive needs many reads in flight.** One read at a time gives about
  7,000 reads a second, while 32 in flight give more than 100,000. The
  helper pool starts 4 threads by default (`LXL_HELPERS`, at most 64;
  `native/rt.c` `rt_pool_start`), so the server must start about 32. That
  is the measurement that will eventually justify io_uring.
- **These are WSL2 numbers.** They include Hyper-V's storage stack and the
  VHDX file on NTFS. The ~1 ms flush suggests the flush does reach the
  device, but this doesn't prove it. The virtual disk also reports itself as
  rotational with 512-byte sectors, so the server must not trust what the
  device reports. Correctness work doesn't need the real drive, because the
  simulated disk covers crashes. Performance numbers that we publish should
  be repeated on bare-metal Linux (section 8).

## 4. Design

### 4.1 Files and pages

- **The page file.** It is made of 4 KiB pages, opened through the kernel's page
  cache (since 9.125; `O_DIRECT` before), and
  read and written only in aligned 4 KiB units. Pages 0 and 1 are the two
  meta pages. Every page ends with a CRC32C (x86-64-v3 has the `crc32`
  instruction) and its own page number, so a page read from the wrong
  location is detected as well as a corrupt one.
- **Meta pages.** Each holds:
  - a checkpoint number;
  - the root page of each B+tree (the catalog is itself a tree);
  - the free-list root;
  - the batch number the checkpoint covers;
  - the log position to replay from;
  - a CRC.

  Checkpoint *n* writes meta page *n* mod 2. Recovery uses the valid meta
  page with the higher checkpoint number.
- **Page reuse.** Checkpoint *n* frees the pages that checkpoint *n−1*
  referred to and that it replaced. Those pages become reusable once meta
  page *n* has been flushed and no live snapshot reads them. Until then,
  recovery could still fall back to checkpoint *n−1*. The free list is
  itself copy-on-write and saved with each checkpoint, so recovery never
  has to walk the whole tree.
- **Flush errors are fatal.** If `fdatasync` fails, the server stops and
  recovers on restart. It never retries the flush. This is PostgreSQL's
  lesson from 2018 ("fsyncgate"): after a failed flush, Linux may already
  have discarded the dirty pages.

### 4.2 B+trees and keys

- Each table is a B+tree clustered on its primary key, and every table must
  declare one. Each secondary index is a B+tree keyed on the index key
  followed by the primary key. Page locations move at every checkpoint;
  primary keys don't.
- Keys are encoded so that comparing their bytes gives SQL order. That
  covers integers, `DECIMAL(38)`, text with the binary UTF-8 collation,
  booleans, timestamps and composite keys. The tree then only ever compares
  bytes.
- A value larger than about a quarter of a page goes to overflow pages.
  This is a small version of TOAST: no compression, at least at first.

### 4.3 The page cache

- A hash table maps page numbers to frames, with clock eviction. It is
  owned by one thread, so it has no latches.
- A frame is pinned only while a coroutine is parked holding a reference to
  it.
- The size is set at startup, and the cache never grows past it.
- Range scans read the next leaves ahead of time, with several reads in
  flight (section 3).

### 4.4 Transactions

1. **Execute** (may park). The transaction reads through the cache and
   records each leaf page it reads together with that page's version. Its
   writes stay in a private buffer.
2. **Prepare** (may park). The transaction loads the leaf pages its writes
   will touch.
3. **Commit** (cannot park; the server traps if it does).
   - Check that every recorded leaf version is unchanged. If one has
     changed, abort with SQLSTATE `40001`, which Postgres clients already
     treat as "retry".
   - Apply the writes and bump the versions of the leaves they change.
   - Append the log record to the current batch.
4. **Reply after the flush.** At the end of the loop turn, the batch is
   written and flushed. A reply goes out only after the flush that covers
   everything its transaction observed. That holds for read-only
   transactions too, so no client sees data that a crash could still lose.

Checking leaf versions also catches phantoms. An insert into a range that
another transaction scanned changes a leaf it read. A leaf split changes
versions too, which can cause a false conflict. A busy leaf page can also
cause false conflicts, so measure how often that happens before checking
anything finer, such as individual rows.

A single SQL statement outside `BEGIN` is a transaction of its own and
rarely conflicts. With `BEGIN` … `COMMIT`, a transaction can span network
round trips without holding anything. It only records versions.

### 4.5 Snapshots and checkpoints: one mechanism

A page is copied when it is written only if some live snapshot can still
see the current version. If nothing holds a snapshot, a page is changed in
place in memory.

- **Read-only transactions** (`START TRANSACTION READ ONLY`, and long
  reports) take a snapshot. They never abort and never block a writer.
- **A checkpoint is itself a snapshot.** It writes the snapshot's changed
  pages to new locations, in parallel. Then it flushes, writes the meta
  page and flushes again. Commits continue while it runs.

A snapshot's old page versions stay in memory until the snapshot ends.
That memory has a budget. A snapshot that exceeds it is cancelled, like
PostgreSQL's "snapshot too old" error.

### 4.6 The log

- **Segments.** The log is made of preallocated 64 MiB segments that are
  reused once a checkpoint no longer needs them.
- **Records.** Each holds a batch number, the after-image of each changed
  row (table, key, value, or a delete), and a CRC32C. There are no page
  images.
- **Written once.** Each batch is padded to a 4 KiB boundary, so a block
  that has been flushed is never written again. A torn write can then only
  damage the batch still in flight, never one that has been acknowledged.
  Padding costs at most 4 KiB per flush, about 4 MiB a second at 1,000
  flushes a second.
- **Generations.** Each segment header carries a generation number, so
  records left over from a segment's previous use are never replayed.
- **Recovery.** Load the newest valid meta page, then replay the log from
  its position until the first record whose CRC, generation or batch
  number doesn't follow on.
- **Replication** later uses the same log: a replica replays the log it is
  sent.

### 4.7 The wire protocol

The server is the mirror image of `lib/pgwire.lxl`:

- the startup message, SCRAM-SHA-256 and TLS through `lib/tls`;
- the simple query protocol;
- the extended query protocol: Parse, Bind, Execute and Sync, with prepared
  statements whose plans are cached;
- `COPY FROM STDIN` for bulk loads;
- cancel requests.

Binary formats are supported for the column types we have. `pg_catalog` is
decided later (section 0).

### 4.8 SQL and execution

- **Types.** `bigint`, `int`, `boolean`, `numeric(p,s)` with p ≤ 38 (the
  Lexell `Decimal`), `text`, `bytea` and `timestamptz`.
- **Statements.** `CREATE TABLE` (a primary key is required), `CREATE
  INDEX`, `DROP`, `INSERT`, `UPDATE`, `DELETE`, `BEGIN`, `COMMIT`,
  `ROLLBACK`, and `SELECT`. `SELECT` supports `WHERE`, `ORDER BY`, `LIMIT`,
  inner and left joins, `GROUP BY` with the common aggregates, and
  parameters.
- **Left out.** Triggers, rules, inheritance, user-defined types,
  extensions, PL/pgSQL, and collations other than binary UTF-8. Views come
  later, if at all.
- **Planner.** Rules, not costs (as first built; the cost-based optimizer
  that followed keeps them as its fallback: `design/lexdb-optimizer.md`):
  - an equality on the primary key gives a point lookup;
  - a prefix of the key gives a range scan;
  - otherwise the longest matching index prefix is used, then a full scan;
  - joins are index nested loops, falling back to a hash join when the
    inner side has no usable index;
  - `ORDER BY` uses an index when one fits, and sorts otherwise.
- **Executor.** A register-based bytecode VM, as in SQLite. Later, prepared
  statements and stored procedures could be compiled to native code with
  Lexell's own backend (section 7).

## 5. Staged plan

Each stage ends with a gate that can be measured, and its results are
written into this note.

**D0: the disk interface and the simulated disk.**
- A `Disk` interface (read, write, flush, allocate) with two
  implementations:
  - the real one: the page file through the page cache (since 9.125), the log segments `O_DIRECT`, on the helper pool or io_uring;
  - a simulated one that keeps writes that haven't been flushed separately.
    A "crash" keeps a random subset of them and tears some at 512-byte
    boundaries.
- Page CRC32C and the two meta pages.
- A Lexell version of the probe, to compare with section 3's C numbers.
- Gate: the meta-page switch survives every crash point the simulation
  produces.

**D1: one copy-on-write B+tree with checkpoints.**
- Byte keys and byte values, the page cache, checkpoint and recovery from
  the meta pages, the free list.
- Gate: random operations, with a crash at random points, checked against a
  simple in-memory map. Recovery must give exactly the last checkpoint's
  contents.

**D2: the log, group commit and transactions.**
- Commit as in 4.4 and 4.6, page-version validation, `40001` aborts.
- Gate:
  - after any simulated crash, every acknowledged commit is present and
    nothing else is;
  - a bank-transfer test with many concurrent coroutines keeps the total
    constant, which shows serializability;
  - measure commits per second against batch size on the real drive.

**D3: the pgwire server with the first SQL.**
- `CREATE TABLE`, `INSERT`, `SELECT` by key and range, `UPDATE`, `DELETE`,
  `BEGIN`/`COMMIT`, and the types in 4.8.
- Gate: Lexell's `postgres` client and `psql` connect and run the
  statements, and a pgbench-like load is measured.

**D4: the rest of version 1's SQL.**
- Secondary indexes, joins, `COPY`. (Read-only snapshots, `ORDER BY`,
  `LIMIT` and aggregates came earlier. Indexes, joins and `EXPLAIN` are
  built: 9.5. `COPY` is not yet.)

**D5: io_uring**, behind park/wake, when D2 to D4's numbers show the
helper pool is the limit.

**Later:**
- replicas fed by the log;
- `pg_catalog`;
- enterprise-drive defaults;
- native-compiled procedures;
- running the measurements on bare metal.

## 6. Costs and what is given up

- **One core does all writes.** At around 1,000 flushes a second on this
  drive, the flush is the limit long before the CPU is. Read scaling comes
  later from replicas.
- **Commits abort under contention**, and clients have to retry `40001`.
  Hot pages, such as a counter row or an append-only key at the right edge
  of the tree, conflict more than row locks would.
- **A large transaction's writes are buffered in memory**, so bulk changes
  go through `COPY` or a size limit.
- **Every checkpoint rewrites the path from each changed leaf to the
  root.** That amplifies writes, which wears flash. Measure it in D1 and D2.
- **Long snapshots hold memory** until they finish or hit the budget.
- **The rule-based planner is weak at analytical joins** over many tables.
  That is deliberate.
- **The helper pool means threads** and rules out `task.workers` after the
  pool starts (exit 15). The server is one process.

## 7. Ideas under consideration

- **Procedures compiled by Lexell.** A stored procedure written in Lexell
  could be compiled to native code at `CREATE PROCEDURE` and run inside the
  commit step. That only works if procedures cannot reach FFI or unsafe code.
- **Deterministic simulation of the whole server.** The simulated disk from
  D0 could be extended to the network and the clock, as TigerBeetle does.

## 8. Open questions

- **Bare-metal measurements.** Where should the published numbers come
  from: a Linux boot on this machine, or a second NVMe attached to WSL2 with
  `wsl --mount --bare`? WSL2 is fine for development and for crash
  correctness.
- **`pg_catalog`** (section 0).

## 9. As built (D0 to D3, snapshots, D4's indexes and joins)

Built on 2026-11-09 on branch `lexdb`, about 6,300 lines in
`cmd/lexdb*.lxl`: `lexdb_base` (errors, CRC32C, a generator), `lexdb_disk`
(real and simulated files), `lexdb_page` (page formats), `lexdb_store`
(cache, trees, transactions, log, checkpoints, recovery, snapshots),
`lexdb_sql` (lexer, parser), `lexdb_exec` (catalog, rows, keys, planner,
statements, sessions), `lexdb_wire` (protocol 3.0) and `lexdb` (the
server). Tests: `python3 lexell/tests/lexdb.py` (62 programs in
`tests/lexdb/run`, under `LXL_CHECK=1`).

    lexell/compiler/out/lxlc lexell/cmd/lexdb.lxl -o lexdb
    ./lexdb /path/to/data 127.0.0.1:5433 /path/to/sockets
    psql "host=127.0.0.1 port=5433 user=me dbname=lexdb"
    psql "host=/path/to/sockets port=5433 user=me dbname=lexdb"

Each address after the data directory is listened on: `HOST:PORT` over
TCP, a directory as a Unix socket named `.s.PGSQL.PORT` in it, or any other
path with a `/` as the socket file itself (9.54).

### 9.1 What differs from the design

- **Nodes are decoded into records** (`lexdb_page.Node`: arrays of keys,
  values and children) rather than worked on as slotted pages. Simpler;
  the cost is a decode per load and an encode per checkpoint. Measure before
  changing it.
- **Large rows go to a companion tree, not to overflow pages** (9.29): a
  key is at most 512 bytes, a row at most 64 MiB (error 54000).
- **Old versions are kept per node, not per page**, as copies made when a
  commit changes a node a snapshot can see (4.5). Slots a snapshot may
  still reach are kept until it ends, and not evicted. A checkpoint is not
  a snapshot as 4.5 suggests: it encodes every dirty node inside one `with`
  (no park), then writes the pages outside it. That pause grows with the
  dirty set; it is the first thing to measure under a large write load.
- **The checkpoint waits for the log.** The meta page is written only after
  the log holds every commit the checkpoint includes. Without that, replay
  from the checkpoint's log position could re-apply an older batch over a
  newer, unlogged one and leave a transaction half applied.
- **Deleting does not merge nodes**: an empty node leaves its parent, an
  underfull one stays. A dropped table's pages are freed by the
  checkpoints after the drop, a few hundred internal pages read by each
  (9.32).
- **Statements outside a block are retried** up to 10 times on 40001 (the
  client has seen nothing of the failed try). In a read-write block each
  statement waits, after it runs, until what it read is durable, since its
  result goes out before COMMIT (4.4).
- **Interpreted, not bytecode.** The executor walks the statement's tree.
- **No bytea, dates or times yet.** Schemas are built (9.20).
- **Trust login**: no password, no TLS. The server listens on loopback by
  default; a Unix socket gets the umask's mode (0755 under 022: only its
  owner can connect), not PostgreSQL's 0777.
- **A simple query with several statements** runs each in its own
  transaction, not one implicit transaction as PostgreSQL does.
- **Log segments are zero-filled** when made, not only allocated: a flush
  after writing into an allocated, unwritten extent cost twice as much
  (1.6 ms against 2.9 ms per pgbench transaction with one client).

### 9.2 Tests and what they catch

- `store_crash`: 40 seeds, three crashes each, at a random acknowledged
  commit, with a 3-node cache (evictions), 64 KiB log segments and a
  checkpoint every 24 KiB of log; the recovered tree must equal a model.
  Removing the flush before the meta page fails it (3 of 120).
- `store_bank`: 30 runs of 6 tasks making transfers with think time
  (conflicts and retries), a crash at a random moment: the money adds up
  and every acknowledged transfer survives. Skipping validation fails it
  at once. It does not catch removing the checkpoint's wait for the log
  (above): the window is narrow and a random crash rarely lands in it.
- `store_ckptwait` builds that window: a log flush held open (the simulated
  disk's `holdFlushes`), a later commit, a checkpoint, a crash. Recovery
  must give a prefix of the commits; without the wait 17 of 30 crashes leave
  a transaction half applied.
- `store_snapshot`: 60 snapshots totalling 1,200 accounts while 300
  transfers commit, with a 20-node cache; keeping no old versions fails it.
  A snapshot over the budget gets 72000.
- `exec_index_diff`: two tables with indexes and copies of them without,
  under the same random inserts, updates and deletes; 1,200 random queries
  and joins (index lookups and ranges against full scans, per-row lookups
  against hash joins) must agree, with a 12-node cache. Leaving the old
  index entry behind on UPDATE (974 differ) or DELETE (1,021), or making a
  range's lower bound exclusive (109), fails it.
- `exec_join`: each index, join and EXPLAIN feature once, checked by hand.
- `exec_index_diff` also compares ORDER BY/LIMIT and MIN/MAX through
  indexes with sorts, RIGHT JOIN with the LEFT JOIN the other way, FULL
  JOIN with the LEFT JOIN plus the unmatched rows, scans longer than a
  batch, and filtered indexes with plain scans. Caught: a backward cursor
  repeating a row, WHERE below a RIGHT JOIN, ON filtering the kept table,
  rows not added to a filtered index, a stale entry, `x >= 0` taken to
  imply `x > 0`, an implication across columns.
- `store_back`: backward scans equal forward scans reversed, with the
  transaction's own writes and in snapshots.
- `wire_client`: `lib/postgres` against the server in the same process.
- `store_real`: the real file system: write, reopen, read.

### 9.3 Measurements

pgbench 16.15 on the development machine (section 3: WSL2, consumer NVMe),
2026-11-09, `-M prepared`, a table of 10,000 rows, the server with its
defaults (`LXL_HELPERS=32`), 5 s runs, one run each:

| workload | clients | tps | latency |
|---|---:|---:|---:|
| UPDATE by key, then SELECT it (autocommit) | 1 | 611 | 1.6 ms |
| same | 8 | 1,146 | 7.0 ms |
| same | 32 | 3,376 | 9.5 ms |
| same | 64 | 5,376 | 11.9 ms |
| SELECT by key | 8 | 26,668 | 0.30 ms |
| BEGIN READ ONLY, two 100-row aggregates, COMMIT, beside 16 writers | 8 | 2,266 | 3.5 ms |
| (the 16 writers meanwhile) | 16 | 3,481 | 4.6 ms |

Size and memory (2026-11-09, the native backend): the binary is 993 KB
(773 KB through C), linking only libc. Resident memory: 4.0 MB at a fresh
start (33 threads: the main one and 32 I/O helpers); 6 MB with the
10,000-row table; 8.7 MB under 32 writing and 8 reading clients; 111 MB
after inserting 300,000 rows of about 80 bytes (a 34 MB data file), 112 MB
after a full scan and a 1,000-group GROUP BY over them. Restarted on that
database: 26 MB idle, 63 MB after a full scan (now 2.7 MB and 45 MB: 9.13). Memory is the cache, which
grows as pages are read and is not given back; a query's own memory is
small (rows stream in batches; groups keep running totals).

One client is close to the drive's flush (about 1 ms, section 3); more
clients share flushes (group commit). No run had a failed transaction.
These are first numbers, not a comparison: PostgreSQL on the same machine
is the comparison to make.

### 9.4 Next

1. io_uring: measured (9.17), the decision is the user's (a runtime
   change). For file reads only it saves at most 17 us of system calls per
   cache miss on the SQL thread; for the whole event loop, sockets too.
2. Conflicts per row, not per leaf (built: 9.19).
3. Smaller items, in the order the user set (after schemas):
   - built: an uncorrelated `IN (subquery)` as lookups (9.21);
   - built: `WITH` before INSERT, UPDATE and DELETE, and `INSERT ...
     SELECT` (9.22); not done: data-modifying CTEs (`WITH d AS (DELETE
     ... RETURNING ...)`), which wait for `RETURNING`, and `UPDATE ...
     FROM`, the way to join a CTE into an UPDATE (now only through
     subqueries);
   - built: a correlated subquery's value as a lookup's key (9.23);
   - built: correlated subqueries in GROUP BY and in aggregates'
     arguments (9.24); not done: an aggregate inside a correlated
     subquery's reference to its parent (`HAVING (SELECT ... WHERE c.id =
     min(o.cust))`), which PostgreSQL evaluates in the parent;
   - built: ORDER BY inside an aggregate (`string_agg(x, ',' ORDER BY
     x)`, 9.25); not done: `array_agg` and `json_agg`, whose results
     depend on it too;
   - built: hashing a correlated scalar subquery with an aggregate (a
     count per customer) as a grouped run (9.26); not done: the same
     with GROUP BY, HAVING or DISTINCT in the subquery, and choosing
     between the hash and per-row lookups by row counts (now: lookups
     whenever an index path uses the reference).

   Waiting for row counts (costs, which the user has left for now: section
   0): choosing hash or index per row (9.9), and when an IN subquery's
   values are too many for lookups (now a fixed 1,000: 9.21).
   Functions in FROM and arrays (built: 9.27), `op ANY/ALL (array)`
   (built: 9.28). Not done:
   - `ANY`/`ALL` with a subquery other than `= ANY` and `<> ALL` (`x < ANY
     (SELECT ...)`: 0A000);
   - an index range from `col < ANY(array)` (only `= ANY` is a lookup);
   - subscripts (`a[1]`), `array_length`, `cardinality`, `array_agg`,
     `@>`, and array comparisons other than equality (now: by text);
   - functions in the select list (`SELECT generate_series(1, 3)`);
   - a function's rows are all made before they are read: a LIMIT does
     not stop generate_series early (max_statement_mem bounds it);
   - arrays of more than one dimension; binary numeric array parameters;
   - other set-returning functions (`regexp_split_to_table`, the JSON
     ones), and generate_series over dates (no date types yet).
4. Schemas (built: 9.20). Not done:
   - privileges (`GRANT`, `AUTHORIZATION`), which wait for logins (item 9);
   - `$user` in the search path as the login's name (now it is a schema
     name looked for like any other);
   - `current_schema()` and `current_schemas()`;
   - the `pg_catalog` and `information_schema` views, which clients and
     tools use to list schemas and tables (decided later: section 0);
   - `SHOW` of PostgreSQL's own settings (`server_version` and the rest).
5. Plans kept per prepared statement (built: 9.17).
6. Whole-server crash tests through the wire protocol (built: 9.18).
7. COPY; then the cost questions (section 0), with EXPLAIN ANALYZE's
   counts as the evidence.
8. Large rows (built: 9.29). Not done:
   - a large row whose columns before its long texts are more than its
     leaf holds (about 1.3 KB less the key) is read whole by any query; so
     is one whose large part is not a text (many medium texts, a large
     numeric);
   - compression;
   - space: a page holds three chunks; values loaded in random order fill
     84% of the pages with data, in key order 90% (9.30).
9. Authentication (SCRAM) and TLS, so the server can leave loopback.
10. The checkpoint pause under a large write load; io_uring if the helper
   pool is the limit (D5).
11. Batches, not rows (the user's backlog, 2026-11-09). The executor works
   a row at a time: a scan's callback gets one entry, `decRow` turns it
   into a `[]Val` (a tagged value per column), and each expression,
   condition and aggregate (`accumulate`) is evaluated for that row. The
   per-row cost is the dispatch and the tagged values, not the arithmetic.
   The question: process a leaf's rows as a batch, with each needed column
   decoded into a plain array (ints as `[]int`, a NULL bitmap), and run
   conditions and aggregates over the arrays. Measure first: the share of a
   scan's time now in decoding, dispatch and the B+tree walk.
    A prototype is built for aggregates over one table (9.47): 4 to 5 times
    faster.
12. Fast aggregation with SIMD (the user's backlog, 2026-11-09), on top of
   item 11: `sum`, `count`, `min`, `max` and filters over a column array
   with AVX2 (Lexell already requires x86-64-v3). Lexell has no vector
   types or intrinsics; SIMD is reached only through C runtime functions
   (as `hash.crc32c` is). Either needs a language or runtime change: the
   user's decision. Without SIMD, batches alone may give most of the gain
   (tight loops over arrays); measure that before deciding.
13. ALTER (the user's request, 2026-11-09), in steps: (1) the actions that
   rewrite no row: ADD COLUMN, RENAME COLUMN, RENAME TO, SET and DROP NOT
   NULL (built: 9.34); (2) DROP COLUMN (built: 9.35); (3) ALTER COLUMN
   TYPE (built: 9.36); (4) (built: 9.37) SET
   SCHEMA, ALTER INDEX ... RENAME, ALTER SCHEMA ... RENAME. Column
   defaults, ADD COLUMN ... DEFAULT among them, are built (9.38).
14. Constraints (the user's request, 2026-11-09), in steps: (1) UNIQUE
   (built: 9.39); (2) CHECK (built: 9.40); (3) FOREIGN KEY, with NO ACTION and RESTRICT
   (built: 9.41); (4) the CASCADE, SET NULL and SET DEFAULT actions
   (built: 9.42).
15. SERIAL and COPY (the user's request, 2026-11-09), in steps: (1)
   sequences, SERIAL and identity columns (built: 9.43); (2) RETURNING, for
   clients to read the ids back (built: 9.44); (3) COPY (built: 9.45).
16. Window functions (the user's request, 2026-11-09; built: 9.46).

A review against PostgreSQL 16 (2026-11-10), with the gaps in tiers and a
proposed order of work, is in [lexdb-gaps.md](lexdb-gaps.md).

### 9.5 Indexes and joins (D4)

- **An index is a tree of its own.** Per row, its key is the indexed
  columns then the primary key, and its value is the primary key. Each
  column is a marker (1 a value, 2 NULL, so NULLs sort last as in
  PostgreSQL) and then the column in key order. The index's definition is
  part of its table's catalog entry, and the catalog maps its name (prefixed
  by byte 1) to the table, so CREATE INDEX and DROP INDEX are transactional.
  INSERT, UPDATE and DELETE keep every index in step in the same
  transaction. A unique index is checked by scanning its value's prefix:
  the scan reads the leaf, so two transactions adding the same value fail
  one with 40001. NULLs never clash.
- **Numeric keys** encode the canonical decimal: 0x80 for zero; 0x81, the
  exponent of the leading digit and the digits for a positive value; 0x7F
  and all of that complemented for a negative one. 1.5 and 1.50 give the
  same key, so numeric primary keys and GROUP BY on numerics work.
- **The rules choose a path per table**: the primary key or an index, by
  the whole primary key equal, then a unique index fully equal, then the
  most leading equalities and a range on the next column; the primary key
  wins a tie. Range ends are inclusive, because a bound coerced to the
  column's type may be rounded. Every row is checked against the
  conditions.
- **Joins run in the order written.** A table whose path takes its values
  from the tables before it is looked up per row (a nested loop through a
  key or an index). Otherwise it is read once into memory and matched by a
  hash of the equalities that link it (none: a cross product). Each WHERE
  conjunct is checked at the first table where its columns are known. For
  a LEFT JOIN, the WHERE conjunct is checked after the NULL row is made, and
  only ON decides the match. Rows are read in batches of 256, because a
  scan holds the transaction and the lookups need it in between.
- **EXPLAIN** prints a line per table: its path and how it joins. **EXPLAIN
  ANALYZE** runs a SELECT and adds, per table, the lookups or probes made,
  the rows tried and joined, a hash table's rows and LEFT JOIN null rows,
  then the result's rows and time. On 1,000 customers and 10,000 orders,
  one customer's orders: the hash join reads all 10,000 orders to find 4
  (3.4 ms); with an index on `orders(cust)`, 1 lookup and 4 rows (0.04 ms).
  Writing the FROM list in a good order is the user's job until costs come
  (section 0).
- **Composite indexes** are used by their leading equalities and a range on
  the next column, and for ORDER BY and MIN/MAX on the columns after the
  equalities.
- **Filtered indexes** (`CREATE [UNIQUE] INDEX ... WHERE predicate`) hold
  only the rows whose predicate is true; a filtered unique index makes its
  columns unique among those rows ("one open task per owner"). The
  predicate is kept in the catalog as SQL text (`lexdb_sql.exprText`, parsed
  again when the table is read). The planner uses one only when the
  query's conditions on that table imply the predicate: the same
  conjunct, a comparison of a column for its `IS NOT NULL`, or comparisons
  with constants or parameters (`x >= 3` implies `x > 0`; plans are made
  per execution, so a parameter's value counts). A usable filtered index
  scores one more than an unfiltered one, so `WHERE status = 'open'` alone
  scans just the open rows. EXPLAIN marks it `(filtered)`.
- **RIGHT and FULL joins.** The kept table is read once and its rows marked
  as they join; after the scan its unmatched rows go on, with NULLs for the
  tables before it, through the tables after it. No WHERE conjunct is
  checked below the last RIGHT or FULL JOIN, and the table's own ON
  conditions decide matches without filtering it.
- **Indexes give order.** The store scans backward too. When the first
  table's path yields the ORDER BY order (its key after its equalities,
  an index's key ending with the primary key), in one direction, there is
  no sort and a LIMIT stops the scan; DESC reads backward, NULLs first as in
  PostgreSQL. A full scan switches to an index for its order only with a
  LIMIT or for MIN/MAX (else a sort costs less than a lookup per row).
  MIN or MAX of one column is the first non-NULL value in that order.
  EXPLAIN says `order: sort` or `order: the scan's`.
- **Not yet:** a hash join's table must fit in memory; CREATE INDEX on a
  large table buffers every entry in its transaction; no expression
  indexes; mixed ASC/DESC orders and MIN with MAX in one query are sorted
  or aggregated the plain way.

### 9.6 Grouping and aggregates

- **Running totals.** Each aggregate call of a query (shared when two are
  the same text) is an accumulator per group, and the expressions use its
  slot (`#agg`). A grouped query holds, per group, its first row and its
  accumulators, not its rows.
- **Functions:** count, sum, avg, min, max, string_agg, bool_and, bool_or,
  every, variance, var_samp, var_pop, stddev, stddev_samp, stddev_pop;
  `agg(DISTINCT x)` and `agg(...) FILTER (WHERE ...)` on any of them (kept
  in the call's name, "count distinct filter", the filter as the last
  argument). avg and the variances divide at 16 places as PostgreSQL does
  for integers; for numeric columns PostgreSQL keeps more places in the
  variances. stddev is a square root by Newton's method.
- **GROUP BY** takes expressions, output positions and output names (an
  input column first), and **HAVING**. A grouped query may use a column only
  inside an aggregate, inside a GROUP BY expression, or from a table whose
  whole primary key is grouped (42803 otherwise, as in PostgreSQL); nested
  aggregates and aggregates in WHERE or GROUP BY are 42803 too.
- **SELECT DISTINCT** drops repeated output rows as they come, so a LIMIT
  still stops the scan; its ORDER BY may use only its outputs (42P10).
- **Not yet:** ORDER BY inside an aggregate (string_agg's order is the
  scan's), GROUPING SETS and ROLLUP, DISTINCT ON, grouping in an index's
  order without a hash table.
- **Tests:** `exec_agg`, checked by hand. `exec_index_diff` compares grouped
  aggregates on the indexed and plain tables, DISTINCT with GROUP BY,
  FILTER with WHERE, and HAVING with the groups filtered in the test;
  ignoring DISTINCT (36 differ), FILTER (64) or HAVING (29) fails it.

### 9.7 Operators and functions

- `[NOT] LIKE` and `ILIKE` (ASCII case folding) with `ESCAPE`, matching by
  character; `[NOT] IN (list)` with SQL's NULLs (no match and a NULL in
  the list is NULL); `[NOT] BETWEEN`, parsed as two comparisons;
  `IS [NOT] DISTINCT FROM`; `CASE`, both forms, evaluating only the branch
  taken; nullif, greatest, least, concat, substr/substring, strpos, trim,
  ltrim, rtrim, replace, left, right.
- The planner reads an IN list on a key column as a lookup (or range) per
  value, in key order, so ORDER BY and MIN/MAX still come from the scan;
  `LIKE 'abc%'` on a text column as the range from 'abc' to 'abd'. A
  bound too long for a varchar column matches nothing rather than failing.
- `IN (SELECT ...)` says it is not supported yet (0A000).
- Tests: `exec_ops`, checked by hand; `exec_index_diff` uses the new
  operators in its random conditions and compares IN with a chain of ORs,
  NOT IN with NOT of it, LIKE with substr and CASE buckets with FILTER
  counts. Unsorted IN keys (6 differ), a LIKE bound past its prefix (5) and
  an IN path taken for a full scan (11, a bug the test found) fail it.

### 9.8 Subqueries

- Scalar `(SELECT ...)`, `EXISTS (SELECT ...)` and `x IN (SELECT ...)`,
  with `NOT`, anywhere an expression goes: WHERE, ON, the select list,
  ORDER BY, HAVING, UPDATE's SET and WHERE, DELETE's WHERE, INSERT's
  VALUES. A scalar subquery with more than one row is error 21000; one
  with no rows is NULL. IN follows SQL's NULLs: no match and a NULL in the
  subquery's values is NULL, so `NOT IN` over a NULL keeps no row.
- The parser gives a statement its subqueries, numbered; an expression
  names one (`#sub`, `#exists`, `#in`). Each is planned inside the query
  it is in. A name not among a query's own tables is looked up in the
  queries around it, nearest first, and becomes a parameter numbered after
  the statement's own; the query it is in supplies its value, and a query
  in between passes it down (correlation two levels out works).
- A subquery with no outer names runs once per execution, before the
  query: its value is then a constant to the planner, so
  `id = (SELECT max(id) ...)` is a primary key lookup. IN's values become
  a hash set, probed per row. A correlated subquery runs for each row that
  needs it, with the outer values as parameters, so an index on its
  correlating column is used; its results are kept per outer value (up to
  10,000), and EXISTS stops at its first row. Its conjuncts are checked
  after the others; in the select list or ORDER BY it is evaluated after
  the scan, from the rows kept.
- Hash tables and subquery results moved from the plan to the run, so a
  plan does not change while it runs and a subquery's plan can run inside
  its parent's.
- Numeric keys drop trailing zeros, so a whole number has one key whether
  it came as an integer or a numeric (the IN set needs it).
- EXPLAIN shows each subquery, run once or per row and on which outer
  columns, with its plan; EXPLAIN ANALYZE adds its runs, how many came
  from the cache, and its tables' counts summed over the runs.
- Not yet: `ANY`/`ALL`, correlated subqueries in GROUP BY or in an
  aggregate's arguments (0A000).
- Tests: `exec_sub` (62 statements then, checked by hand); `exec_index_diff`
  compares IN with a correlated EXISTS and with the list of its values,
  NOT EXISTS with a LEFT JOIN's unmatched rows, a correlated count with a
  grouped LEFT JOIN and a scalar with its value, and UPDATE uses
  subqueries, with no differences over four seeds. Mutations: a cache
  that ignores the outer values (63 differ, 20 lines of `exec_sub`),
  NOT IN ignoring a NULL (5, 2), no trailing-zero rule (2 lines), a
  correlated subquery taken as a lookup's key (2 lines), an ambiguous name
  in a subquery taken from outside (2 lines, after adding that case).
- pgbench point selects before and after, alternating, four runs each:
  24,681 and 24,016 tps on average, within the runs' spread (22,800 to
  26,500). The binary is 1.08 MB.

### 9.9 Hashed subqueries (semi-joins and anti-joins)

- A correlated `EXISTS` or `IN` (and `NOT EXISTS`, `NOT IN`) is hashed
  when its outer values appear only in WHERE equalities `inner = outer`
  (outer: an expression of outer values only, `k.g + 1` too) and none of
  them is a lookup's key or a hash join's value: the equalities are taken
  out, the subquery outputs their inner sides (then IN's value), runs once
  per execution, and its rows go into a hash by key. Each outer row
  probes it once, with the same answers as running it: EXISTS is whether
  the key has rows; IN is true if the key has the value, NULL if x is
  NULL or the key has a NULL value, else false; a NULL key has no rows.
  It is a semi-join for EXISTS and IN, an anti-join for their NOTs, NULL-
  aware for NOT IN, and works wherever the subquery is (WHERE, the select
  list, ...).
- It stays per row when an equality is the subquery's lookup key (an
  index on the correlating column), when an outer value is used another
  way (`h.v > k.x`), or when the equality is in an outer join's ON.
- EXPLAIN: `subquery 1 (exists): hashed on o.cust = c.id`; ANALYZE adds
  `(runs 1, probes N)`.
- Measured (10,000 customers, 10,000 orders, NOT EXISTS on the customer,
  no index): 10,953 ms per row, 12 ms hashed, with the same count. With an
  index it stays per row, 21 to 23 ms; hashing would take 12 ms there,
  but for a few outer rows the lookups win: that choice needs row counts.
- Tests: `exec_sub` adds hashed EXISTS, NOT EXISTS, IN and NOT IN with
  NULLs on both sides, two keys, an expression key, the key on a
  hash-joined table, nesting, and the cases that stay per row (82
  statements now); `exec_index_diff` compares b (per row through its index
  on x) with b0 (hashed) for EXISTS, NOT EXISTS, IN, and IN and NOT IN as
  values, keyed on `x` and on `x + 1`, with no differences over four
  seeds. Mutations caught: NOT IN ignoring a NULL value (11 differ, 2
  lines of `exec_sub`), IN's set without the key (23, 3), ON conjuncts
  taken as keys (1 line), a key conjunct left in a hash join's filters
  (1 line, after adding that case). Skipping NULL keys on the build side
  and on the probe side are each enough alone: removing one changes
  nothing.

### 9.10 Subqueries in FROM and CTEs

- `FROM (SELECT ...) [AS] t [(a, b)]` (the alias may be left out, as in
  PostgreSQL 16: `unnamed_subquery`), and `WITH x [(a, b)] AS (SELECT ...),
  ... SELECT ...`, at the top or in any subquery, `[NOT] MATERIALIZED`
  accepted. A CTE sees the ones before it in its WITH and those around it;
  an inner one, or one of a name, hides the outer one or a table of that
  name.
- The parser keeps a CTE as its tokens and parses them again, as a
  subquery in FROM, wherever the CTE is used; scope comes from that. So a
  CTE used twice is planned and run twice: the same rows, more work
  (running it once is in 9.4).
- A subquery in FROM is planned before the query's tables, seeing the
  queries around the query but not its tables (`LATERAL`: 9.12). It runs once per execution,
  before the query, into rows held by the run; its level reads them, with
  no key: at the first level a scan of them, after it a hash join on its
  equalities (or a loop). Its hash keys are by value (`2 = 2.0`), as its
  values keep their own types. ORDER BY and MIN/MAX are not taken from its
  order, and grouping by its columns implies nothing of the others.
- EXPLAIN: `join s: hash on (cust) over rows of subquery 1`, then
  `subquery 1 (from): run once` and its plan.
- Not yet: `WITH RECURSIVE`, `LATERAL`, WITH before INSERT, UPDATE or
  DELETE (0A000; their subqueries may use subqueries in FROM and WITH),
  column aliases for a table (`FROM t x(a)`).
- Tests: `exec_with` (46 statements, checked by hand); `exec_index_diff`
  compares a subquery in FROM with its query, a grouped CTE joined with a
  correlated count, and subqueries in FROM on both sides of a LEFT JOIN
  with the tables themselves: no differences over four seeds. Mutations:
  its hash keys coerced like a table's (23 differ, 4 lines of
  `exec_with`), ORDER BY taken from its scan (21, 2), a CTE seeing itself
  and later ones (1 line), the outermost CTE of a name winning (1 line),
  column aliases ignored (2 lines).
- pgbench point selects, the last commit and this one, two rounds each:
  26,666 / 26,173 and 23,823 / 24,054 tps. The binary is 1.13 MB.

### 9.11 UNION, INTERSECT, EXCEPT and WITH RECURSIVE

- `UNION`, `INTERSECT` and `EXCEPT`, with `ALL` or `DISTINCT`, INTERSECT
  binding first, a query in parentheses with its own ORDER BY and LIMIT;
  ORDER BY (an output column's name or number), LIMIT and OFFSET of the
  whole. Each query is planned on its own (its outer values too); the
  first gives the names. Rows are equal with NULLs alike and numbers by
  value (`SELECT 2 UNION SELECT 2.0` is one row). A different number of
  columns is 42601.
- A CTE used more than once runs once per statement: its rows are kept,
  by its number, in rows the statement's runs share (a run hands them to
  the runs inside it and takes them back); its other uses copy them.
  EXPLAIN ANALYZE shows a use served so: `runs 0, from cache 1`.
- `WITH RECURSIVE x AS (first UNION [ALL] then)`: the first query's rows,
  then rounds of the second over the working table (the rows the last
  round added) until a round adds none. With UNION (not ALL) a row seen
  before is not added, so a cycle ends. The working table is in the
  shared rows; in its own body the CTE names it, only directly in the
  second query (in a subquery, in the first query, or a body not of that
  form: 42P19, as in PostgreSQL). A WITH RECURSIVE CTE that does not
  name itself is an ordinary one.
- **max_recursion.** PostgreSQL has no limit; lexdb has one, as SQL
  Server's MAXRECURSION: at most 1,000 rounds that add rows, then error
  54001. `SET max_recursion = n` (or `TO n`) per session, 0 for no limit,
  `RESET max_recursion` (or `= DEFAULT`) for 1,000. It bounds rounds, not
  rows: a query whose rows multiply each round can still use much memory
  within the limit (a limit on a statement's rows and a timeout are in
  9.4). Other SETs are still accepted and ignored.
- EXPLAIN: `recursive union all`, `first` and `then, per round, over the
  working table` with their plans; ANALYZE adds runs (rounds).
- Tests: `exec_with` (89 statements now, checked by hand): the set
  operations with NULLs and duplicates, precedence, ORDER BY rules; a
  CTE used twice; series, a hierarchy both ways, a cycle with UNION and
  with UNION ALL (the limit), max_recursion set, 0, reset, and at its
  edge; the 42P19 errors. `exec_index_diff` compares UNION with DISTINCT
  over UNION ALL and UNION ALL with the counts added, INTERSECT with AND,
  EXCEPT with AND NOT (a NULL condition: not in the second), and a
  recursive walk (x, x + 1, ...; the working table first or second in the
  join) with the walk done by the test: no differences over four seeds.
  Mutations caught: INTERSECT keeping duplicates, EXCEPT ALL taking all,
  UNION not removing duplicates across its sides, recursion without
  UNION's repeats removed, the limit one round early, the CTE store
  ignoring which CTE; the working table holding all rows so far makes
  `exec_with` run without end (rows multiply), so it fails by time.
- pgbench point selects, the last commit and this one: 25,523 / 25,516
  and 23,467 / 26,871 tps. The binary is 1.19 MB.

### 9.12 LATERAL

- `FROM t, LATERAL (SELECT ... t.x ...) l`, `JOIN LATERAL (...) l ON ...`,
  `LEFT JOIN LATERAL (...) l ON true`: the subquery sees the FROM items
  before it. A query's scope is made before its FROM items and gets each
  table's columns as it is read; a subquery in FROM that is not LATERAL
  plans with them hidden, so it sees the queries around (its use of them
  now works) but not its neighbours (42P01 for those, as in PostgreSQL).
- A subquery in FROM with outer values is a level run per row: its
  values from the row, the subquery run with them (cached per values, as
  correlated subqueries are), its rows joined. On the right of a RIGHT or
  FULL JOIN it is 42P10.
- EXPLAIN: `cross join t: rows of subquery 1, run per row`, then
  `subquery 1 (from): per row, on c.id` with runs and cache hits.
- Tests: `exec_with` (102 statements): top-N per row, LEFT JOIN LATERAL ON
  true, aggregates, UNION inside, nested subqueries, outer columns in a
  FROM subquery of a correlated subquery, the errors. `exec_index_diff`
  compares a LATERAL count with a scalar count and LEFT JOIN LATERAL's
  first row with min(): no differences over four seeds. Mutations caught:
  its cache ignoring the values (31 differ), cached rows not put back
  (38), neighbours visible without LATERAL (2 lines), the level hashed
  instead of per row (41).
- pgbench point selects over six pairs, last commit and this one: 24,339
  and 23,980 tps on average, each pair varying by up to 3,000: noise.

### 9.13 The cache in bytes

- **The budget.** `Options.cacheBytes` (128 MB by default; the server takes
  `LEXDB_CACHE_MB`, else a quarter of the memory since 9.54) replaces a count of nodes. Each loaded node counts an
  estimate of its memory, `lexdb_page.nodeCost`, kept per slot and summed;
  clean nodes are evicted while the sum is over the budget. The estimate
  was fitted to measurements: a node read from disk, its entries' bytes and
  64 bytes a key; a node changed since, its entries' bytes and 144 bytes a
  key; 200 bytes for each child's slot. A test checked the running sum
  against a full recount at every eviction pass over the whole suite.
- **A smaller node.** A node read from disk keeps its keys and values as
  slices of one string, the page's entries, not two allocations an entry.
  A checkpoint does the same for each node it writes (repack), and its
  write list holds those same strings, making each 4 KiB page only as it is
  written. A slice keeps its whole string alive, so a key that moves up
  into a parent on a split is copied. What get and scans hand out is not
  copied (9.14 measured the copies at 14% of a scan). The executor keeps
  nothing beyond a statement, so a page stays alive at most until the
  statement that read it ends.
- **Writes.** A changed node leaves memory only once a checkpoint has
  written it. When the cache is over budget, the writer starts a checkpoint
  after an eighth of `ckptBytes` of log, not all of it. While a checkpoint
  runs and the cache is over twice its budget, a commit that writes waits
  for it to end (the stop line counts these: "commits held").
- **Shutdown** waits for a running checkpoint and then takes its own. It
  used to return at once when the checkpointer was busy, so the next start
  replayed up to `ckptBytes` of log: that was the 26 MB idle after restart.
- **Two bugs found on the way, both older than this change.**
  - Evicting an internal node freed its children's pages, though the
    parent's page still named them. A later checkpoint reused them:
    "page 2398: type 5" after a bulk load with a small cache. The tests
    missed it because their trees had two levels, whose root is never
    evicted.
  - Evicting a parent drops its children's slots, and a transaction's reads
    were validated by slot generation. So a scan bigger than the cache always
    conflicted. A read of a clean leaf now also notes its page and the
    commit it saw. If the slot is gone, the read still holds unless the page
    has been freed since (`freedAt`, 8 bytes per page). Pages are written
    once and never in place.
- **Measured** (300,000 rows of about 80 bytes, 34 MB of pages):

| budget | bulk load, peak RSS | full scan after restart, peak RSS |
|---|---|---|
| before (100,000 nodes) | 112 MB | 63 MB (26 MB idle) |
| 16 MB | 49 MB (3 commits held) | 19 MB |
| 64 MB | 105 MB | 45 MB (all of it cached) |
| 128 MB | 111 MB | 45 MB |

  A restart idles at 2.7 MB. Reads stay within a few MB of the budget.
  Writes reach about three times it at 16 MB: the counted cache goes up to
  twice the budget before commits wait, and the allocator keeps freed
  memory. With a large budget the peak is a bulk load's changed nodes and
  their repacking at the shutdown checkpoint. pgbench point selects, HEAD
  and this over four pairs: 23,866 and 23,318 tps on average, each pair
  varying by over 2,000 tps: noise.
- **Tests.** `store_evict` is new. It uses a tree of three levels (100-byte
  keys) and a 64 KB cache. Over 30 rounds of changes and checkpoints, the
  tree must equal a model, and again after a reopen. Whole scans commit,
  20 of 20. A read whose leaf's slot was dropped conflicts when another
  commit changed that leaf (20 of 20) and commits when it changed another
  (20 of 20). Bugs put back to check the test catches them:
  - children's pages freed on eviction: the test hangs, as the tree breaks;
  - dropped slots always conflicting: a scan's commit fails;
  - the page not checked: conflicted 0;
  - freeing on change not recorded: conflicted 0.

  The store tests that sized their caches in nodes use 2 KB a node now.

### 9.14 A statement's limits

Per session, as PostgreSQL's SET, kept until changed:

- `statement_timeout`: in ms, or with a unit (`'5s'`, `'2 min'`); 0, the
  default, for none. Error 57014 when exceeded. It counts from the
  statement's start, across its retries after a conflict. Every 256th
  row a query looks at (any level of a join, in any query inside it)
  checks the clock, and so does every round of a recursive CTE. lexdb is
  one thread, so a long statement holds up every other session; this
  bounds how long.
- `max_statement_mem`: in kB, or with a unit (`'64MB'`); 0 for none, 256 MB
  by default. Error 53200 when exceeded. It counts an estimate of the rows
  a statement keeps until it ends:
  - its result and sort;
  - its groups;
  - a hash join's built side;
  - subqueries' results and their per-row cache;
  - a CTE's shared rows;
  - a set operation's sides;
  - a recursion's rows;
  - the rows an UPDATE or DELETE changes.

  A query inside another checks against its parent's count plus its own,
  and the parent counts only what it keeps. So a subquery run per row does
  not add up, while one kept does. Rows that stream (a count, a filter, a
  few groups) count nothing.
- `max_recursion` (9.11) is the third. `RESET name`, `RESET ALL` and
  `SET name = DEFAULT` restore the defaults. A SET in a transaction block
  that rolls back is undone, as in PostgreSQL. Bad values are 22023. Other
  SETs are accepted and ignored.
- **Not counted:** a transaction's writes across statements (an explicit
  block of many INSERTs), and the pages kept alive by rows that slice them
  (9.13). The latter is about 1.3 times the count for whole rows; it can
  be more for a small piece of each of many rows, until the statement
  ends. A sort cannot be interrupted by the clock: a statement over its
  time ends after its sort.
- **Tests.** `exec_limits` (78 statements) covers:
  - timeouts of a cross join, an endless recursion, a per-row UPDATE, and
    one in a transaction block (which then fails, 25P02);
  - each kind of row the memory limit counts, with cases sized so the part
    alone fits and what is kept from it does not;
  - streaming queries and per-row subqueries not stopped;
  - SET forms, units, bad values, RESET, RESET ALL, rollback and commit
    of SETs.

  Each count removed, the clock check removed, the limits not handed to
  inner queries, inner queries' temporary rows added to the parent, or
  rollback keeping SETs: each changes the output. One mutant changes no
  output: the check inside the row callbacks removed. The count after the
  scan still stops the statement, only after the rows are gathered.
- **Measured:** pgbench point selects, HEAD and this over four pairs:
  23,826 and 23,501 tps (noise). Three scans and a join of 300,000 rows,
  warm: 0.56 s, the same as before 9.13. 9.13 had made it 0.64 s by
  copying what scans hand out, and this change stops copying it.

### 9.15 Taking turns, and SELECT on a snapshot

- **Turns.** lexdb runs SQL on one thread; sessions interleave when one
  waits (sockets through epoll, the disk through the helper pool). A
  statement whose pages are all in the cache never waits, so it used to
  run to its end while every other session waited. Now the per-row clock
  check (9.14) yields after 0.1 ms of a statement (`TURN_NS`).
- **The runtime.** `task.yield` looked at sockets only every 64th switch,
  so a lone long query let a waiting client in only every 64 turns. It now
  looks every time (commit 608223a8, the user's decision: both runtimes,
  regenerated, reseeded; run.py, run_native.py and httpsrvgen.py pass).
- **SELECT outside a block runs on a snapshot.** A query that yields lets
  other sessions commit meanwhile. Run optimistically, a long scan beside
  writers to its table conflicted on every retry and failed. On a
  snapshot it sees one state and never conflicts. It is serializable:
  read-write transactions are validated in commit order, and a snapshot
  sees a prefix of that order. A snapshot whose old versions passed their
  budget (72000) is retried on a new one. Inside a transaction block
  nothing changed: reads are validated at COMMIT, and a long read there
  can fail with 40001, as in serializable PostgreSQL (`BEGIN READ ONLY`
  for long reads).
- **Measured** (point selects, 4 clients, a 300,000-row cached aggregate
  running all the time on another connection):

| | point-select p50 | p99 | max | point tps | aggregates in 6 s |
|---|---|---|---|---|---|
| before | 109 ms | 122 ms | 224 ms | 44 | 54 |
| turns of 1 ms | 1.34 ms | 3.5 ms | 6.8 ms | 2,668 | 49 |
| turns of 0.25 ms | 0.72 ms | 2.9 ms | 4.3 ms | 4,300 | 47 |
| turns of 0.1 ms | 0.54 ms | 2.7 ms | 4.1 ms | 5,234 | 46 |

  Alone, the aggregate takes 98 ms with turns (no cost seen). Beside 4
  writers updating random rows of its table, it failed every time before
  the snapshot change. After it, it takes 151 ms, while the writers do
  1,572 tps (316 before, held off by the scan). Retrying on a snapshot
  only after a conflict took 299 ms. 16 writers and 8 point readers
  together are the same either way (readers 3,460 tps, writers 3,390).
  Further tuning was stopped at the user's request.
- **Tests.** `exec_turns` runs sessions as tasks on one store:
  - a short session started after a long query ends first;
  - a long sum outside a block, while another session commits transfers
    that keep the sum, gives the sum; every transfer commits;
  - the same query inside a block fails at COMMIT with 40001.

  Never yielding, no turn started, and optimistic SELECTs each change the
  output.

### 9.16 Readers never wait for writers, writers never wait for readers

The user's rule. There are no locks, so the only waits were for
durability. A read showed only what the log held, and when it saw a
commit not yet flushed it waited for the flush: a snapshot as it began,
a read-only commit, and every statement in a transaction block
(`syncReads`). Under write load that is a wait on the writers' flushes.
Beside 16 writers, point selects took 2.2 ms instead of 0.27 ms, and
6 to 14 ms when the drive was slow.

- **Snapshots read as of the last durable commit** (`durableSeq`, moved by
  the writer after each flush). What they show is durable, so they wait
  for nothing; a commit shows once its flush is done, as in PostgreSQL. A
  session's own autocommit write returns only after its flush, so the
  session sees it next.
- **What that needs.** Each change to a node's contents keeps its previous
  version until the change is durable and no snapshot needs it.
  `willChange` is called where contents change, no longer for every node
  marked dirty: a parent on the path is not copied. Freed slots are kept
  likewise (`deferred`), and root changes go into `rootHist`: a snapshot
  starts from the roots as of its commit, through root splits, new and
  dropped trees. `prune` runs after each flush. Replay does not advance
  `seq`, so recovery copies nothing.
- **Transaction blocks read a snapshot too** (`beginBlock`), taken at
  BEGIN, with their own writes over it (forward, backward and point
  reads). Reads are noted. A read of a leaf changed after the snapshot is
  stale at once, as in serializable PostgreSQL. A block that only read
  commits without a check and never fails. A block that wrote checks at
  COMMIT that everything it read is still current, or fails with 40001.
  Its UPDATE, DELETE and INSERT read the live tree (`Txn.live`), since
  what they read is checked at COMMIT the same way and the latest is less
  often stale. With every read checked against the state at COMMIT, the
  block is serializable at its commit.
- **Writers never wait for readers.** Snapshots cost writers only the copy
  of a changed node's old version. A snapshot whose old versions pass
  `snapNodes` is cancelled (72000) and, outside a block, retried.
- **Measured** (16 writers, 8 point readers on a 10,000-row table, 6 s):

| | readers | reader latency | writers | writers failed |
|---|---|---|---|---|
| autocommit writers, before | 3,600 tps | 2.2 ms | 3,480 tps | 0 |
| autocommit writers, after | 12,400 tps | 0.65 ms | 4,430 tps | 0 |
| writers in blocks, before | 3,950 tps | 2.0 ms | 2,300 tps | 3.8% |
| blocks reading the snapshot for DML too | 10,800 tps | 0.74 ms | 2,880 tps | 6.3% |
| blocks, DML reading the live tree (kept) | 11,000 tps | 0.72 ms | 3,000 tps | 1.6% |

  The failures are per-leaf conflicts (9.4). Point selects alone are
  unchanged over five pairs (23,602 and 23,340 tps).
- **Tests.** `store_durable` holds the log's flushes open:
  - a commit is then applied but not durable: it updates a value, splits
    the root, empties and drops a tree and creates one;
  - a snapshot begun meanwhile does not wait and sees the state before,
    exactly, and still does after the flush;
  - 40 rounds take two snapshots in each window (the second after the
    first ended and pruned), each seeing the round before, whole;
  - 20 blocks read their snapshot with their own writes, forward, backward
    and point; a commit fails when a key it read changed after its
    snapshot, and not when one far from its reads did.

  `exec_turns` checks that a block that only reads commits with the right
  sum, and that one that then writes fails. Caught, each put back:
  - snapshots at the applied commit;
  - copies only for live snapshots;
  - root changes not noted;
  - freed slots not kept;
  - prune dropping pending versions;
  - the durable point never moving;
  - a parent not copied on a split;
  - a stale read noted as current;
  - block reads not noted;
  - a commit with writes not checked;
  - the backward fence wrong (by `store_back`).

  Checking own writes before the snapshot in `get` turned out to be only
  a shortcut: the scan merges them anyway.

### 9.17 The read path beyond the cache, and io_uring

The user asked to consider io_uring for reads and writes. It was measured
first against the helper pool, then in lexdb itself. Then they asked
whether uncached plans were the cost.

**The drive, with and without io_uring** (`uring_probe.c`, no liburing;
4 KiB `O_DIRECT` random reads of a 4 GiB file; two runs agreed; the first
run, while the host still wrote the file back, was 2 to 5 times slower and
is left out):

| | IOPS | p50 | p99 | CPU per read |
|---|---:|---:|---:|---:|
| threads, 1 / 8 / 32 | 6,000 / 40,000 / 88,000 | 140 / 173 / 310 us | 330 / 450 / 1,050 us | 16 / 18 / 24 us |
| io_uring, one thread, depth 1 / 8 / 32 / 64 | 5,400 / 40,000 / 85,000 / 98,000 | 160 / 179 / 330 / 554 us | 333 / 472 / 1,060 / 2,040 us | 17 / 9 / 6 / 6 us |
| 4 KiB write + `fdatasync`: pwrite / io_uring linked | 1,080 / 980 a second | 880 / 955 us | 1,450 / 1,700 us | 33 / 78 us |

The drive gives the same reads in flight either way. io_uring costs a
quarter of the CPU per read, and a flush the same time (the device sets
it). The kernel allows io_uring (`io_uring_disabled` 0).

**lexdb, random point selects on 10 million rows (2.9 GB) with a 64 MB
cache**, so nearly every select reads its leaf (pgbench, prepared, 32
clients; CPU per select from `/proc`):

| | selects/s | SQL thread per select | user | system | helpers |
|---|---:|---:|---:|---:|---:|
| before | 8,900 | 110 us | 78 us | 32 us | 87 us |
| after (below) | 14,000 | 68 us | 41 us | 27 us | 80 us |
| the same, all in cache (ids 0 to 99,999) | 41,000 | 23 us | 14 us | 10 us | none |

The SQL thread was saturated, and 98% of its sampled time was user code
(perf, with the symbol map that `LXL_NATIVE_MAP` writes). Planning and
parsing were 1.5%: a prepared point select plans in a few microseconds.
What it was:

- `Wire.fill`, 23%: a new 64 KiB array, zeroed, for every socket read,
  copied byte by byte. Now one buffer per connection, read into directly.
- CRC32C, 17%: a byte at a time. Now `hash.crc32c` in the standard
  library, with the CPU's crc32 instruction (the user's choice), 2%.
- Eviction: the clock scanned every child of each inner node it passed,
  though an inner node on a path in use is nearly always referenced. The
  reference bit is now checked first. Freeing an evicted inner node's
  child slots made and dropped an empty node for each, though they were
  empty already.

**What io_uring would give.** Per cache miss, the SQL thread spends 28 us
of user time and 17 us of system time (the pool: a futex wake, the
eventfd, more turns of the epoll loop). io_uring for file reads would
save at most those 17 us, about a quarter of a miss, and the helpers'
spinning on other cores. Even all in cache, the sockets cost 10 us of
system calls per select, a third of it. An event loop built on io_uring
for sockets too could batch those across sessions. Either is a runtime
change, so it is the user's decision.

**Ascending loads fill their pages.** After those fixes, at 128 MB (the
default cache) a select still read 1.4 pages: the inner nodes did not fit.
Counted: 3,900 of them held 121 of the 128 MB (32.5 KB each, about two
thirds of it the 200 bytes kept per child: 9.4), and still 28% of loads
were inner nodes. And the 10 million rows (1.35 GB of entries) took a
2.9 GB file: every split cut a node in half, so a load in key order left
every page half full for good. A clock count for inner nodes (as
PostgreSQL's usage count) was tried first and changed nothing: the inner
nodes did not fit at all.

Now an insert past every key in the tree (the rightmost leaf, at its end)
splits leaving the left node full: one entry goes right. Up the tree the
same holds while the new child is its parent's last, where the last two
children go right. These are PostgreSQL's rightmost split and SQLite's
quick balance. Other inserts split in half as before.

| 10 million rows loaded in key order | before | after |
|---|---:|---:|
| data file | 2,815 MB | 1,401 MB |
| load (psql, 2,000-row INSERTs) | 135 s | 94 s |
| random point selects, 64 MB cache | 14,000/s, 1.72 reads each | 15,200/s, 1.41 reads each |
| the same, 128 MB cache | 14,600/s, 1.40 reads each | 19,200/s, 1.00 reads each |

`store_fill` loads 40,000 entries of about 100 bytes in three orders and
checks that each reads back whole, forward, backward and by key. Fill:
ascending 98%, descending 51%, random 68% (the textbook 69% for random
inserts). Caught: no end detection, and a leaf split that ignores it
(both 49%). Not caught: the rule applied at the end of any leaf, not only
the rightmost, which changes nothing measurable (random 67%). Nor the
inner-level rule, whose pages are 1% of the total; checked by hand
instead: 961 pages in use against 964 without it.

**A slot not in memory holds no node.** An unloaded child kept a slot of
about 230 bytes (measured: an empty `Node` record 118, `SlotMeta` 85, the
history list 24), and was charged 200, so the cache ran over its budget.
Now the nodes in memory sit in a dense pool (`Db.pool`, `SlotMeta.frame`,
`owner`): a node loaded takes a frame, and one evicted or freed gives it
back, with the pool's last node moved into the hole. A slot not in memory
costs about 117 bytes, charged 120. A stray read of one now stops with an
index error, where it used to read an empty node.

| 10 million rows in key order, random point selects | before | after |
|---|---:|---:|
| 64 MB cache | 15,200/s, 1.41 reads each, RSS 75 MB | 16,700/s, 1.19 reads each, RSS 66 MB |
| 128 MB cache | 19,200/s, 1.00 reads each | 19,800/s, 0.96 reads each |

Caught: `freeNode` not telling the moved node its new frame (5 programs).
A further 40 bytes a slot could come from moving the history lists into a
map (most slots have none) and narrowing `SlotMeta`'s fields.

**Describe once per schema.** libpq, and so pgbench's prepared mode,
sends Bind, Describe portal, Execute, Sync for every execution, and
Describe planned the whole query (catalog lookup included) to report its
columns: 15% of the SQL thread, then Execute planned it again. A prepared
statement now keeps the columns Describe found, with the catalog's write
count then. The store counts the writes to one watched tree
(`Store.watch`, `changes`), which the executor sets to its catalog at
bootstrap; any DDL by any session changes the count. Describe fell to
2.7%; 10 million rows at 128 MB: 19,800 to 21,000 selects/s.
`wire_describe` drives the protocol by hand: one prepared statement run
three times while another connection inserts a row (same columns), then
drops and recreates the table with others (new columns, matching rows).
Caught: a cache never invalidated, and a catalog never watched. Next:
planning at Execute, 17% (9.4).

**A prepared statement keeps its plan.** Execute planned the SELECT every
time: 17% of the SQL thread, catalog lookup included. A prepared
statement now keeps its plan (`PlanCache` in the wire layer's
`Prepared`, passed down through `runCached`, `execIn` and `execStmt`).

- **Keyed by the schema the transaction sees.** A snapshot may predate
  the latest DDL, and a plan made from a newer catalog could name an
  index or a table's tree the snapshot cannot see. So the key is a
  version row in the catalog (`\x02version`), which every DDL statement
  bumps and which is read through the transaction. Concurrent DDL
  statements conflict on it, which serializes them.
- **Never kept when planning looked at a parameter's value:** a LIMIT or
  OFFSET that is not a literal, and the question whether `x > $1`
  implies a partial index's predicate. Both count in `PARAM_LOOKS`.
- **A statement run once** (simple query protocol, `Session.run`) keeps
  nothing.

| 10 million rows, random point selects | before | after |
|---|---:|---:|
| 128 MB cache | 21,000/s, user 25.2 us a select | 22,500/s, user 21.3 us |
| all in cache (ids 0 to 99,999) | 43,400/s, user 11.4 us | 47,200/s, user 9.1 us |

All in cache, system calls (11.3 us a select) now cost more than the
user code: the socket side of the io_uring question.

`exec_plancache` uses two sessions. Covered: one plan for three runs; a
new plan after CREATE INDEX, and after a table is dropped and remade
with other columns; LIMIT $1 and a partial index (5 and 12 rows) never
kept; a block begun before a drop and remake keeps the plan its snapshot
matches and sees the old rows, then plans again after COMMIT; `run`
keeps nothing. Caught:

- DDL not bumping the version (a wrong, empty result);
- the version read outside the transaction;
- LIMIT looks not counted (1 row where 3 were asked);
- partial-index looks not counted (7 rows where 12 were right);
- a one-shot run keeping its plan.

Lexell's PostgreSQL client parsed every query as the unnamed statement,
so a Lexell program never reused a plan. It now has prepared statements
the program asks for (`prepare`, `queryPrepared`, `closePrepared`;
design/pgwire.md 7.2). `wire_prepared` runs them against lexdb in one
process:

- a select run for three ids takes one round trip each;
- a prepared insert;
- the select after another connection remakes the table with other
  columns: lexdb plans it again, where PostgreSQL refuses with 0A000;
- LIMIT $1;
- a statement that does not parse;
- a statement used on another connection.

### 9.18 The whole-server crash test

`tests/lexdb/crash.py` runs a real lexdb process on the real disk.
`crash/client.lxl`, on `lib/postgres`, loads it from 12 connections:

- transfers in blocks: two balance updates and a log row;
- prepared inserts of about 180 bytes, which split the tree;
- deletes of each worker's own acknowledged rows.

After 0.3 to 3 s the server is killed with SIGKILL, or every fifth round
stopped with SIGTERM, when it must exit 0. Every fourth round the
restarted server is killed again during recovery. The server runs with a
4 MB cache, 1 MB log segments and a checkpoint every 512 KB of log
(`LEXDB_CACHE_MB`, `LEXDB_SEG_KB`, `LEXDB_CKPT_KB`), so kills land in
evictions, segment switches and checkpoints.

After each round, a check on the restarted server, against every round's
records:

- the 1,000 accounts still sum to 1,000,000;
- every acknowledged insert is there and every acknowledged delete gone
  (an operation in flight at the kill may go either way);
- no row is there that was never attempted;
- every row's worker and note are what its id says;
- per worker, the index and the scan count the same rows.

A kill leaves the kernel's page cache, so this tests the server's own
path: sockets, group commit, checkpoints, recovery. A power cut is the
simulated disk's (`store_crash`).

40 rounds (seed 2) passed: 240,451 acknowledged writes and 387 in flight
over 32 kills, 10 of them in recovery, and 8 clean stops. Recovery took
0.02 to 0.1 s. Two planted bugs were caught in the first round, and put
back:

- a commit acknowledged before its flush: 9 acknowledged inserts missing;
- replay stopping at the end of a log segment: acknowledged deletes back
  and inserts missing.

The test is not in the quick suite (`tests/lexdb.py`): 40 rounds take
about three minutes.

It also shows the cost of page-level conflicts. About 15% of all
operations failed with 40001 (43,339 of about 284,000): transfers among
1,000 accounts in a few leaves collide even when they touch different
accounts. That is the baseline for per-row conflicts (9.4), next.

### 9.19 Conflicts per row

A commit failed when any leaf it read had changed since, even for another
row in that leaf. Transfers between 1,000 accounts in a few leaves failed
15% of the time in the crash test (43,339 of about 284,000 operations),
and 3% in the mixed benchmark.

- **A read is a key range** (`Mark{tree, lo, hi, seq}`), as of the commit
  it saw:
  - a point read, found or not, is `[key, key+"\x00")`;
  - a scan's chunk runs from its cursor to the leaf's fence, or to the
    key where its callback stopped (a backward scan the other way);
  - adjacent chunks merge, so a long scan is one range.
- **Committed writes are kept** in commit order (`Db.wlog`: seq, tree,
  key; a dropped tree is a write to all of it). There are at most
  `WLOG_MAX` (131,072). Past that the older half goes, and a read older
  than what is kept fails its check (a conflict).
- **A commit fails only when a write committed after a read falls in the
  read's range.** That is the check of backward-validating OCC, in key
  ranges, so an insert into a range a transaction scanned conflicts with
  it: no phantoms. A block's reads are its snapshot's, as of `snapSeq`,
  so a write applied but not yet durable when it began counts as after.
- **Leaf identity no longer matters.** A split, an eviction or a freed
  page used to need care (`Mark.page`, `freedAt`), and both are gone.

| | before | after |
|---|---:|---:|
| crash test, conflicts by round 10 (seed 2) | 11,739 | 122 |
| crash test, acknowledged writes by round 10 | 63,839 | 68,177 |
| mixed: 16 writers in blocks, failed | 2.96% (814) | 0.04% (11) |
| mixed: 8 point readers | 20,800/s | 20,300/s |

The 11 failures left are real: two writers updating the same one of
10,000 rows. The write log costs about 70 bytes a write kept, at most a
few MB, outside the cache's budget.

`store_rowconflict` covers, all in one leaf:

- two transactions updating different rows (both commit), and the same
  row (the second fails);
- an insert into a scanned range (a phantom: fails), and at its exclusive
  end (commits);
- scans stopped by their callback, forward and backward: an insert inside
  the read part conflicts, one past it does not;
- a missing key read and then inserted (fails), and its neighbour
  (commits);
- a tree dropped after a read of it;
- a block, where a neighbouring row passes and its own row fails;
- a read older than the kept log (`setWriteLogMax`).

Caught, each put back:

- exact keys only, no ranges;
- an inclusive range end;
- writes of the read's own commit counted;
- a drop not logged;
- the floor ignored;
- blocks' reads not noted;
- a scan's stop ignored;
- a missing key not noted.

### 9.20 Schemas

- **Names.** `schema.table` anywhere a table is named; `s.t.c` as a
  column (the schema is not checked: the column is `t.c`). The parser
  joins a qualified name with `QSEP` (`\x1f`, which no identifier holds);
  `public.t` is `t`.
- **The catalog.** A table's key is its qualified name, so public's tables
  keep the keys they had and old databases need no change. A schema is a
  row of its own (`\x03name`). An index lives in its table's schema: the
  same index name may be used in two schemas.
- **The search path.** `SET search_path TO a, b` (also `= 'a, b'`, `SET
  SCHEMA 'a'`, `RESET`). It is the session's, and its open transaction
  carries a copy (`Txn.path`). `findTable` looks an unqualified name up
  along it: the first schema holding it. A new unqualified table or index
  goes in the first schema on the path that exists. With none:
  3F000, as in PostgreSQL.
  - A ROLLBACK restores the path from before its block, as it does the
    other settings.
  - The default path is `[]` (public alone), so a statement pays nothing
    for it: point selects in cache ran at 46,500 to 48,500/s before and
    after, user time 9.0 to 9.3 us each.
- **Kept plans and descriptions** depend on the path: a prepared SELECT's
  plan is keyed by the catalog version and the path, and the wire's kept
  description (9.17) by the catalog's changes and `Session.pathVersion`.
- **`CREATE SCHEMA [IF NOT EXISTS]`**, **`DROP SCHEMA [IF EXISTS] ...
  [CASCADE | RESTRICT]`**. DROP refuses (2BP01) while the schema holds a
  table; CASCADE drops them and their indexes. public cannot be dropped.
- **`SHOW name`**, **`SHOW ALL`**: lexdb's settings, and
  `transaction_isolation` (read committed since 2026-11-30; serializable before).

Not done: `ALTER ... SET SCHEMA`, privileges, `$user` in the path (a
schema named `$user` is looked for and usually not there, which is what
PostgreSQL does for a user without one), `current_schema()`, and the
`pg_catalog` and `information_schema` views.

`exec_schema` covers:

- public's t and s's t side by side, and a join of the two;
- the path finding s's t first and a table only in public;
- an unqualified CREATE going in s;
- the same index name in two schemas, EXPLAIN naming it, DROP INDEX found
  by the path or qualified;
- UPDATE and DELETE of s.t;
- a block using the path from before BEGIN and one SET in it, and the
  ROLLBACK restoring it;
- a prepared SELECT planning again when the path changes;
- DROP SCHEMA refused, then CASCADE;
- the errors.

`wire_prepared` adds a prepared `SELECT *` described again when only the
path changed.

Planted and caught, each put back: public not normalised, the path
ignored, the plan's key without the path, an index outside its table's
schema, DROP SCHEMA ignoring its tables, ROLLBACK keeping the path, a
block not given the path at BEGIN or at a SET in it, the wire's
description kept across a path change, CREATE ignoring the path.

### 9.21 IN (subquery) as lookups

`col IN (SELECT ...)`, the subquery uncorrelated, was a filter over a full
scan even with an index on col. Such a subquery already runs once before
the tables are read, so its values are known when each level builds its
scans.

- **The path.** `choosePath` takes it as it takes an IN list: as the
  column after the equalities, on the primary key or an index
  (`Path.inSub`). `pathScans` makes a lookup per distinct value, in key
  order. The condition stays a filter, so what IN means (NULLs, numbers
  against text) is decided as before. A value not of the column's type is
  left out of the lookups rather than being an error.
- **Too many values.** There are no row counts yet to choose by. Past
  `IN_LOOKUP_MAX` (1,000) distinct values the level reads the whole table
  instead (`Scan.whole`), not the whole index. Such a path never serves an
  ORDER BY, since that read is in primary key order.
- **Measured.** In 10,000 rows, `region IN (3 values)` reads 300 rows
  instead of 10,000.

`exec_insub` compares each result with the same query written so no path
can use it (`region + 0 IN ...`):

- on an index, on the primary key, in a join's second table;
- the subquery giving nothing, 3 values 10,000 times (still lookups),
  NULLs, a value twice, text, numeric and unconvertible values for an
  int column;
- more than 1,000 values on the key and on the index, with ORDER BY still
  sorted;
- DELETE with it, and EXPLAIN.

Caught, each put back:

- no fallback;
- the path serving ORDER BY;
- an unconvertible value as an error;
- values kept with duplicates;
- the path never chosen.

Not caught, as expected: the fallback reading the whole index (the same
rows, only slower), and NULLs looked up (the subquery's values never hold
them).

### 9.22 INSERT ... SELECT, and WITH before INSERT, UPDATE and DELETE

- **`INSERT INTO t [(cols)] SELECT ...`**, or the query in parentheses.
  The query is kept as the statement's `inner[0]`, with its own
  subqueries. It runs to its end before the first row goes in, so `INSERT
  INTO t SELECT ... FROM t` never reads its own rows. Its rows go through
  the same checks as VALUES' (`insertOne`): types, NOT NULL, the key,
  the indexes. A parameter in the query takes its type from what it is
  compared with there.
- **`WITH ... INSERT | UPDATE | DELETE`.** A CTE is parsed again where it
  is named (9.10), so it needs no executor change: it is used in an
  INSERT's query, or in an UPDATE's or a DELETE's subqueries. Recursive
  CTEs work too.

Not done:

- `RETURNING`, and with it data-modifying CTEs;
- `UPDATE ... FROM` and `DELETE ... USING`;
- `INSERT ... ON CONFLICT`;
- `DEFAULT VALUES` and `DEFAULT` in a VALUES row (there are no column
  defaults yet).

`exec_insertsel` covers:

- all columns, a column list with expressions, a query in parentheses;
- a table into itself;
- a duplicate key from the query (an error, nothing inserted);
- too many columns, and NULL into NOT NULL;
- WITH before INSERT (plain and recursive), UPDATE and DELETE;
- a parameter's guessed type;
- a block rolled back;
- WITH before CREATE (an error).

`exec_with`'s case of a refused `WITH ... INSERT` now uses CREATE TABLE.

Caught, each put back:

- the query's rows cut short;
- the query's subqueries not its own;
- no parameter type from the query;
- the column count unchecked.

### 9.23 A correlated subquery's value as a lookup's key

`b.id = (SELECT min(id) FROM c x WHERE x.grp = a.grp AND x.id > a.id)`
was a filter over every row of b, for every row of a: path values had to
be free of correlated subqueries (`valBefore`), since those run per row
(`fillCur`) and a path's values were evaluated without them.

- **Choosing.** A path's key value (`keyBefore`) needs only to use the
  tables before its level; a correlated subquery whose references are
  among them, or the parent query's, qualifies. Equalities, ranges and IN
  lists all take such values. A value using the level's own columns stays
  a filter.
- **Running.** Before the level is read for a row of the tables before it,
  `pathCur` runs the path's correlated subqueries (memoized by their
  references' values, as a filter's are) and the scans are built with
  their values. The condition stays as a filter, so a subquery giving no
  row (NULL: no key) or two rows (an error) means what it meant.
- **Per row.** A level whose path holds such a value is read per row
  (`pathOuter`), never hashed once: in a subquery, a value using only the
  parent query's columns still changes from one run to the next.
- **Measured.** "Each row's next row in its group" over 1,000 rows reads
  990 rows of b instead of 1,000,000.

`exec_corrkey` compares each result with the same query written so no
path can use it (`col + 0`):

- the primary key and an index;
- a range;
- an IN list;
- NULL and two-row subqueries;
- a subquery keyed by its parent's correlated subquery, and a join's
  second table inside a subquery keyed so;
- a value using the table's own columns.

Caught, each put back:

- never a key;
- such a level hashed once;
- the values not computed before the scan;
- the level's own columns allowed in the key.

### 9.24 Correlated subqueries in GROUP BY and in aggregates

`sum((SELECT count(*) FROM o WHERE o.cust = c.id))` and `GROUP BY (SELECT
grp FROM c WHERE c.id = o.cust)` were refused: grouping happens in
`runQuery`'s row callback, and a correlated subquery cannot run there
(the run and the transaction are held by the read).

- **Rows kept, then grouped.** When a GROUP BY key, an aggregate's
  argument or its FILTER holds a correlated subquery (`groupCorr`), the
  callback only keeps the rows, counted against `max_statement_mem`.
  Then each row's subqueries run (`fillCur`, memoized by their
  references' values) and it is grouped (`addToGroup`, the grouping
  shared with the usual path). Without such a subquery nothing changes.
- **A scalar subquery written twice is one.** `SELECT (subquery), count(*)
  ... GROUP BY (subquery)` needs the two to match, as PostgreSQL matches
  them by their text. The parser now gives a scalar subquery the same
  number as an earlier one with the same tokens at the same level
  (`Stmt.src`). It also runs once per row instead of twice. Only scalar
  subqueries: a FROM subquery's rows are moved into its level, so two
  levels cannot share one.

`exec_groupcorr` compares each result with the same answer written with a
join:

- sum of a correlated count, max per group, count(DISTINCT ...);
- GROUP BY a correlated subquery, and HAVING on it;
- FILTER (WHERE EXISTS correlated);
- MIN with a correlated argument;
- two subqueries differing in one token kept apart; the same text twice
  in FROM still two levels;
- the kept rows over `max_statement_mem` (256 kB: an error; no limit:
  the answer);
- EXPLAIN ANALYZE's runs: 1,000, one per distinct reference.

`exec_sub`'s refused sum of a correlated count now gives its answer.

Caught, each put back:

- the rows not kept (the old refusal's case);
- the kept rows not charged;
- FILTER's values not computed;
- no merging;
- merging regardless of the text.

### 9.25 ORDER BY inside an aggregate

`string_agg(name, ',' ORDER BY k DESC NULLS LAST, name)`.

- **Parsing.** The keys follow the call's arguments. The call's name
  carries their directions (`string_agg order:Da`: `a` ascending, NULLs
  last; `A` ascending, NULLs first; `d` descending, NULLs first; `D`
  descending, NULLs last), as it already carries DISTINCT and FILTER.
  `collectAggs` takes them off into `AggSpec.order` and `dirs`.
- **string_agg** keeps each value with its own separator and its keys,
  and sorts when it finishes (stable: ties keep the order the rows came
  in). Each value but the first is preceded by its own row's separator,
  as in PostgreSQL. The other aggregates accept ORDER BY and ignore it:
  their results do not depend on order.
- **Correlated keys** group later, as correlated arguments do (9.24).
- **`exprText` shows the ORDER BY** (`string_agg(name, ',' order by k
  desc)`). It is the key equal calls share an accumulator by: without the
  directions, two calls differing only in them shared one.

`exec_aggorder` covers:

- ascending and descending;
- per group;
- NULLs' default places and NULLS FIRST/LAST;
- two keys;
- each row's separator, forward and backward;
- sum with ORDER BY;
- DISTINCT;
- two orders in one query;
- a correlated key;
- no rows;
- ORDER BY in a function that is not an aggregate (42883).

Caught, each put back:

- DESC ignored;
- NULLs always last;
- NULLS FIRST not parsed;
- separators by arrival;
- ties unstable;
- accumulators shared across directions, and `exprText` without them;
- the second key ignored.

### 9.26 A correlated scalar aggregate as one grouped run

`SELECT c.id, (SELECT count(*) FROM o WHERE o.cust = c.id) FROM c` ran the
subquery once per distinct `c.id` (memoized). Without an index on
`o.cust`, each run read all of o.

- **When.** `hashSub` now also takes a scalar subquery that:
  - is one aggregate row (no GROUP BY, HAVING, DISTINCT, LIMIT or
    OFFSET, and no subquery in its output);
  - refers to its outer row only in equality keys;
  - has no path that already uses those references.

  That last rule is the one EXISTS and IN follow (9.10): with an index on
  the key, a lookup per row reads only the rows it needs.
- **How.** The key's inner sides become the subquery's GROUP BY, and it
  outputs the key, then the aggregate. `runHashed` keeps a value per key.
  For a key with no rows, or a NULL outer key, the value is the aggregate
  over no rows: count 0, sum NULL, `coalesce(sum(x), 0)` 0,
  `count(*) + 1` 1. It is computed once, from fresh accumulators.
- **Measured.** For 50 customers over 9,990 orders, o is read once
  (9,990 rows) instead of 50 times (499,500).

`exec_hashagg` compares each result with the same subquery written with
`LIMIT 1`, which is not hashed and returns the same single row:

- counts, and a key with no rows;
- sum, coalesce and count + 1 over no rows;
- max;
- an extra filter;
- two keys;
- a NULL outer key;
- in WHERE;
- a non-equality reference (not hashed);
- a key with an index (not hashed);
- EXPLAIN and the rows read.

Caught, each put back:

- the no-rows value left NULL;
- never hashed;
- LIMIT allowed (wrong answers: the limit applies to the grouped run);
- not grouped by the key.

Not caught, as expected: dropping the NULL-key check, since NULL keys are
never stored and the lookup misses anyway.

### 9.27 generate_series, unnest and arrays

The user uses `generate_series`, and `unnest(a, b, ...)` to pass arrays of
data as parameters and turn them into rows (`INSERT INTO t SELECT * FROM
unnest($1::int[], $2::text[])`).

- **Functions in FROM** are subqueries. `generate_series(start, stop [,
  step])` or `unnest(array, ...)`, with `[WITH ORDINALITY] [AS alias
  [(columns)]]`, parses as a FROM subquery whose select items are the
  arguments and whose `srf` names the function. Planning is a subquery's:
  - an argument using an earlier FROM item makes it LATERAL (implicitly,
    as in PostgreSQL), run per row and memoized;
  - its columns come from its arguments' types (`srfCols`);
  - a single-column function with an alias and no column names takes
    the alias as its column (`generate_series(1, 3) g`).

  At run time `execSrf` evaluates the one row of arguments and makes the
  rows.
- **generate_series** over int4, int8 or numeric, by the arguments'
  widest type. A step of 0 is an error. A NULL argument gives no rows.
  Past the type's range it stops.
- **unnest** sets the arrays side by side, the shorter padded with NULLs.
  A NULL array gives no rows.
- **Arrays** are one-dimensional. Their value is PostgreSQL's text form
  (`{1,"a b",NULL}`), so `Val` is unchanged and results go out with the
  array's OID as PostgreSQL sends them.
  - A cast (`'{1,2}'::int[]`, `$1::text[]`) checks each element against
    the element type and writes the canonical form. `ARRAY[a, b]` builds
    one.
  - A parameter cast where it is used (`$1::int[]`) is described to the
    client as the array type. Binary array parameters (int2, int4, int8,
    bool, text, varchar elements) become the text form at Bind.
- **Fixed on the way:** a column name repeated in one FROM item (`(SELECT
  1 AS a, 2 AS a) x`, and unnest's columns, all named `unnest`) resolved
  to the first column, so `SELECT *` showed it twice. Now each is its own
  column (marked internally, `DUPSEP`, the mark off in output names), and
  a reference to the name is ambiguous (42702), as in PostgreSQL.

`exec_srf` covers:

- generate_series up, down, numeric, int8, empty, NULL and its errors;
- the alias as the column; WITH ORDINALITY;
- LATERAL per row of a table;
- a series joined to a table's key (a lookup per value);
- unnest of several arrays with padding, NULLs and quoting, empty and
  NULL arrays;
- casts and their errors (a bad element, no braces, two dimensions);
- `ARRAY[]`;
- the column types and parameter types a client is told;
- `INSERT ... SELECT * FROM unnest($1::int[], $2::text[])`;
- the rows over max_statement_mem.

A raw-protocol client (Parse with unknown types, Describe, Bind with
binary arrays, as pgx does) was checked by hand: the parameters are
described as int4[] and text[], and three rows come back, a NULL and a
quoted element among them.

Caught, each put back:

- repeated names shared;
- no ordinality;
- no padding;
- descending series ending wrong;
- casts not typing parameters;
- functions not LATERAL;
- the alias not the column;
- elements unchecked.

### 9.28 op ANY (array) and op ALL (array)

`WHERE id = ANY($1)` passes a list of keys as one parameter, one plan for
any number of them (an IN list's plan is per length).

- **Parsing.** After a comparison operator, `ANY`, `SOME` or `ALL` and a
  parenthesis: with an array, the call `"any op"` or `"all op"` (x,
  array); `exprText` writes it back, so filtered-index predicates and
  aggregate keys keep it. With a subquery, `= ANY` is `IN` and `<> ALL`
  is `NOT IN`; other operators with a subquery are refused (0A000).
- **Values**, as PostgreSQL: ANY is true if one comparison is, else NULL
  if an element or x is NULL, else false; an empty array gives false
  (ALL: true) whatever x is. Elements are read as x's type.
- **Lookups.** `col = ANY(array)`, the array from constants, parameters
  or earlier tables, is a lookup per element on the column's key or
  index (`Path.inArr`, beside the IN list and the IN subquery), shown
  as "lookup for each element of the array". Elements not of the
  column's type are skipped there and the condition, which stays,
  decides. From an earlier table (`JOIN t ON t.id = ANY(p.ids)`) it is
  recomputed per row.
- **Parameters.** `col op ANY($1)` describes `$1` as the array of the
  column's type, so drivers send an array (binary, as pgx does, or text).

`exec_any` covers:

- ANY, SOME and ALL with each kind of answer, NULLs and empty arrays;
- text elements, quoting and case;
- lookups by key and by index (2 rows read of 10,000), with a repeated
  and a missing key;
- a parameter: its type, and one plan kept;
- `<> ALL`; `= ANY` and `<> ALL` with subqueries, and the refusal;
- an array column joined per row;
- a filtered index whose predicate uses ANY, and a row inserted later;
- errors.

`WHERE id = ANY($1)` through the server with a binary int4 array from a
raw-protocol client: `$1` described as int4[], and the rows found.

Caught, each put back:

- NULL elements ignored;
- an empty array NULL;
- ALL as ANY;
- never a lookup;
- no array parameter type;
- the array not recomputed per row;
- `<> ALL (subquery)` as IN;
- exprText losing the operator.

### 9.29 Large rows

A row whose leaf entry would be over `MAX_ENTRY` (1,350 bytes) used to be
refused (54000). Now it is cut into chunks, kept in a **companion tree** of
its table (id `tree + OVF`, 2^40), as PostgreSQL's TOAST keeps them in a
table of their own. The leaf keeps a 14-byte stub: a mark (0xFF), 1, the
value's length and its CRC32C. A value that itself begins with 0xFF is
stored with one more 0xFF before it, so a stub is never mistaken for a value.

- **Only where commits apply.** The log, a transaction's writes, conflict
  checks and what `get` and scans return all carry the value as written.
  `putValue` cuts it when the commit applies (and so again when recovery
  replays the log). Snapshots, checkpoints, eviction and recovery needed no
  change: the companion is an ordinary tree.
- **Chunks** are keyed by the row key's length, the key and the chunk's
  number (the length keeps one key's chunks from mixing with a longer
  key's). A chunk fills one leaf entry. They change only with their row,
  so they need no conflict marks of their own.
- **Before a commit applies**, `writeNeeds` also loads the companion's
  leaves for the key's chunks when the write makes or removes a large value.
  An overwrite or delete removes the old chunks, the ones found under the
  key, not as many as the stub's length says, so a damaged stub cannot make
  a commit run on (9.30). Dropping the table drops the companion tree.
- **Reading back** (`unstore`): the chunks are read and checked against the
  stub's length and CRC. A live read that finds them changed since it read
  the stub (a commit between, while it loaded a page) fails with 40001, as
  its commit would have. A snapshot reads them as of its snapshot.
- **Limit:** 64 MiB a row, the wire's largest message.
- **Fixed on the way (not only large values):** a commit that emptied a
  leaf unlinked it, and its keys' range went to a neighbour. A later write
  of the same commit into that range, with the neighbour not in memory,
  panicked the server, because a commit cannot load a page. This happens
  when rows are deleted and put back in one transaction. Checked against
  the old store: 300 such commits with a small cache panicked within the
  run. Now an empty node is unlinked only when the nodes that take its
  range are in memory; otherwise it stays, empty.

`store_big` covers:

- 60 crashes against a model, with values of every size (either side of a
  leaf's largest, values beginning with 0xFF or shaped like a stub, up to
  40 KB) over a cache of a few nodes; then every row deleted and no chunk
  left;
- a snapshot reading an overwritten large value;
- a live scan finding a row's chunks replaced by a value of the same length
  (40001: the CRC tells);
- the next table's id (a companion's must not raise it);
- limits: a 513-byte key, a value over 64 MiB, a megabyte, a 512-byte key
  with a large value;
- a dropped table's chunks;
- the delete-and-refill commits above.

`exec_big` does the same through SQL:

- 40 rows to 120 KB; reads through an index, ORDER BY and backwards;
- updates to larger, to small and to large; deletes;
- reopening from the checkpoint and the log;
- a megabyte parameter;
- a primary key too large.

Planted bugs, each put back (the run was stopped for low memory before
the last one):

- caught:
  - chunks kept on delete;
  - chunks kept on overwrite;
  - the companion not loaded;
  - empty leaves always unlinked;
  - the CRC unchecked;
  - the companion not dropped;
  - a companion's id raising the next table's;
  - `get` giving the stub;
  - a backward scan giving the stub;
- not confirmed:
  - no escape: reported not caught, probably because the diff held raw
    bytes and the script's grep treated it as binary;
  - the last chunk cut short: not run.

### 9.30 Large rows: measured, and full pages in random order

Measured on real files (`fdatasync` per commit), 1,000 rows of 20 KB in a
table `d (id, title, body)`, beside a table `e (id, title)` without bodies:

| | key order | random order |
|---|---:|---:|
| insert, a row of each table (two commits) | 2.2 ms | 2.2 ms |
| pages that are data, before | 90% | 57% |
| pages that are data, after | 90% | 84% |
| scan of d for its titles | 9.1 ms | 11.4 ms |
| scan of e for its titles | 0.2 ms | 0.2 ms |

- **Space.** Chunks put into the middle of the companion tree split
  leaves in half, so values loaded in random order left them half full.
  Now a companion leaf splits just after the new entry, or else just before
  it, when both halves fit. A run of chunks then fills its leaves, as a
  load in key order does. Tables' splits are unchanged. In `store_big`,
  300 values of 8 KB in random order: 96% data, 61% without the change.
- **Chunks are removed by walking their range** in the companion, not by
  the count the stub's length gives. A stub that claimed 8×10^18 bytes (a
  planted bug made one) kept the commit removing chunks indefinitely.
- **Reading.** A scan that needs only `title` costs 45 to 55 times as
  much with the bodies: every row's chunks are read and put together.
  This is the next step (9.4, item 8).
- **Measuring with the simulated disk misleads.** The first run took
  147 ms a row. A profile (`perf`, with the `LXL_NATIVE_MAP` symbol map)
  put 93% of the time in the simulated disk's flush, which copies the
  whole log segment to model a crash. With 64 MB segments that is 64 MB
  per commit. The tests use 1 MB segments. Measure on real files.

### 9.31 Reading only the columns used

A large row was read whole however little of it a query used (9.30).
This was done in three steps, all built:

1. **A SELECT decodes only the columns it names** (`narrow`, after
   `buildQuery` in `planSelect`). For each table it reads, the columns
   named anywhere in the statement (its parts and its subqueries, which is
   where correlated references are) are decoded. The others are skipped in
   the row and read as NULL (`decRowNeed`). A `*` anywhere in the statement
   means all. A SELECT's results depend on nothing else. UPDATE and DELETE,
   which write rows back whole, are not planned there, and `narrow`
   checks the statement is a SELECT.

   This applies to every row, not only large ones. The 40 test programs
   are its check: a column missed would read as NULL. Planted bugs, each
   caught by `exec_sub`:
   - names in subqueries not collected;
   - names in join conditions not collected;
   - names in ORDER BY not collected.
2. **Long texts are stored after a row's other columns.** A row with a
   text of `LONG` (256) bytes or more begins with tag 6 and its column
   count; each such text is tag 5 and its length in its place, its bytes
   after the last column, in column order. The other columns stay at the
   row's start. The count keeps a column added later reading as NULL
   rather than as the long texts' bytes. Rows with no long text are
   written as before. `exec_big` reads such rows column by column and
   whole, and checks each long text's first and last bytes. Planted:
   the long texts' offsets not advancing, caught by those bytes (lengths
   alone did not catch it).
3. **A large row's start stays in its leaf.** A stub is now version 2: the
   length and CRC, then the value's first bytes, the chunks holding the
   rest (version 1 stubs are still read). How many is the writer's
   choice: `Txn.putRow`'s head, as many as the leaf holds. The executor
   gives a row's columns before its long texts (`rowHead`), so the table's
   leaves stay small. A store-chosen amount (all the leaf holds) left three
   rows a leaf and a random-order load 80% data. The head is in the write
   and in the log: a put with a head is log op 5, its length after the
   value, and `frameLen` counts it.

   `getPart`, `scanPart` and `scanBackPart` give a large value's stub as
   it is; `partOf` gives its first bytes and `whole` the value. A SELECT
   with columns narrowed reads this way. A row whose used columns are all
   in its first bytes (`fitsIn`: the columns before the long texts are
   there, and no long text is used) is decoded from them; any other is
   read whole.

   Measured as in 9.30, scanning `d` for its titles:

   | | before | after | e (no bodies) |
   |---|---:|---:|---:|
   | key order | 9.1 ms | 0.48 ms | 0.20 ms |
   | random order | 11.4 ms | 0.30 ms | 0.21 ms |

   Space is as before: 90% and 84%.

   `exec_big` counts the large values read whole (`Stats.wholes`):
   - none for a scan of titles, an index scan, or a backward scan;
   - every row for a sum of the bodies, one for a body by key, and one for
     a long text column.

   `store_big` writes values with a head and reads them in part, again
   after a crash: recovered from the log. One value's length puts its log
   frame 2 bytes into a page.

   Planted, each caught:
   - no head passed;
   - a used long text taken as being in the first bytes;
   - a Part scan, forward or backward, reading whole;
   - the log losing the head;
   - a frame's length counted without the head's 4 bytes. Not caught
     until the frame was placed on a page boundary: frames are padded to
     pages, so 4 bytes matter only there.

### 9.32 Freeing a dropped table's pages

A drop freed only the nodes in memory. A node not in memory has no slots
for its children, so the pages under it were never freed: dropping a
table that was mostly on disk leaked nearly all of it.

**The dropped subtrees.** When a slot not in memory is released, its page
and the height of the subtree under it go on `Db.dropped`, instead of the
page alone going to the free list. Its subtree is on disk as it was
written: a node is evicted only clean, and only after its children.

**The walk.** Each checkpoint, before it writes, takes the list and reads
up to `DROP_READS` (256) of its pages (`walkDropped`). An internal page's
children go on the list one level lower; a page of height 0 is a leaf and
is freed without being read. Every page reached is freed as the
checkpoint's other pages are: free once the checkpoint is durable. What
is left of the list is written with the checkpoint, a list like the free
list (`Meta.dropped`, `(page, height + 1)` pairs), and an open reads it
back. A crash at any point leaves each page in one of: a tree, the dropped
list, the free list.

**Heights.** The walk first read every subtree whose height it did not
know, leaves included. A drop's nodes in memory are mostly internal ones
whose children are not loaded, so this read about as many leaves as the
cache's internal nodes have children. Now a drop loads the first leaf of
the tree and of its companion (`writeNeeds`: a few pages), the depth of
that leaf gives the tree's height, and each node released gets its height
from its depth. Heights also go through the slots kept for snapshots
(`Deferred.height`). A height not known (-1) is learned by reading down
the first children (`heightAt`).

**Checked** by `store_drop`, with `audit`. Audit reads a closed data file's
last checkpoint and counts each page's uses. Every page must be in exactly
one of: a tree, a dropped subtree, the free list, a list page.
- A table of 3,000 rows, three levels deep, with a companion tree: 775
  pages. One checkpoint at two reads leaves 671 pages to free. A reopened
  store goes on from there, and the 15 internal pages left take 8
  checkpoints, so the leaves are not read (41 before the heights).
- Afterwards every page but tree a's is free. Writing the rows again does
  not grow the file.
- 12 crashes at random points of a drop and its walk, with commits to
  another tree going on. Some come with the walk partway done in the
  durable checkpoint. Each recovers with nothing lost or freed twice and
  every committed row there.

Planted, each caught: an internal page's children not walked; leaves of
known height read; the list not read at open; the rest of the list not
kept; unloaded subtrees leaked (as before); children one level too low;
the height stored off by one; the depth off by one at the drop; the drop
loading nothing; the deferred release losing the height; freed pages not
given back; freed pages listed again (a page twice).

**Measured** on real files, a table of 400,000 rows of 250 bytes (26,800
pages, 105 MB):

| | the drop's commit | checkpoints walking | the next checkpoint |
|---|---:|---:|---:|
| reopened, nothing in memory | 1.5 ms | one, 26 ms (117 reads) | 7 ms |
| everything in memory | 13 ms | none | 21 ms |

Times vary between runs: another run of the second row gave 8.7 ms and
8 ms.

The walk's time is its reads: 117 took 27 ms, 0.7 ms of it decoding. The
data file is opened with O_DIRECT (since 9.125: buffered), and each read waits for the device
(here WSL2's virtual disk). The reads park the checkpoint's task on the
helper pool: commits and queries go on, and only the checkpoint's end is
later.

Not done:
- **The free list is written whole by every checkpoint.** After this drop
  it is 26,800 pages, 53 list pages. A 10 GB table would add 2.5 million,
  20 MB a checkpoint until they are used again. (Built: 9.33, the free
  pages as runs.)
- **A large drop is freed over many checkpoints.** A 10 GB table has
  about 10,000 internal pages: about 40 checkpoints, and checkpoints come
  with the log's growth (`ckptBytes`). With few writes after the drop,
  the space comes back slowly. The reads are one at a time; several at
  once would shorten each checkpoint's share.

### 9.33 Free pages as runs

Every checkpoint wrote the free list whole, and an open read it whole: a
page number for each free page (9.32). Measured on real files, a table of
4 million rows (1 GB, 268,000 pages) dropped and freed:

| | free pages 6 | 268,000, a list | 268,000, runs |
|---|---:|---:|---:|
| a checkpoint of one row | 2.1 ms | 44 ms | 2.1 ms |
| an open | | 43 ms | 1 ms |

A 10 GB table would have added about 0.4 s to every checkpoint.

**Runs.** The free pages are now kept, in memory and on disk, as runs of
consecutive pages: `(first, count)` pairs, highest first, no two touching
(`runsOf`, `mergeRuns`). The pages of a dropped table are mostly
consecutive: those 268,000 pages are 2 runs. A checkpoint turns the pages
it frees into runs (sorting them) and merges them with the free runs. The
list is written as before, on list pages named by a new meta field,
`Meta.runs`. A file written before keeps its flat list in `Meta.free`;
an open reads either and takes both as runs, and the file's next
checkpoint writes runs. The free page count is summed from the runs
(`Stats.free`; a separate counter was one more thing to keep right).

**The lowest page first.** `allocPage` takes the lowest free page, from
the last run. Before, it took the last page freed. Lowest first keeps the
free pages at the file's end together, where they could later be cut off.
Checkpoints before the drop are not slower: 1.9 to 2.4 ms both ways, on
100 MB and 1 GB.

**The worst case** is a free page between every two used ones: then a
run is a page, and the list is twice what a flat one was.

**Checked** by `store_drop`. The audit gives runs, and the earlier steps'
counts are unchanged but for one list page fewer. Added: a file whose
free list was rewritten flat, as before runs, opens with its pages as
runs, and after a write its checkpoint has runs, nothing lost.

Planted, each caught:
- a page given out, its run not shortened;
- touching runs not joined;
- a run one page short;
- freed pages not added when the checkpoint is durable;
- a flat list ignored at open;
- runs ignored at open;
- this checkpoint's freed pages not written;
- the highest page given out.

Not done: cutting the file's free tail; a file does not shrink.

### 9.34 ALTER TABLE, without rewriting rows

`ALTER TABLE [IF EXISTS] [ONLY] name` and then:
- `ADD [COLUMN] [IF NOT EXISTS] name type [NOT NULL | NULL]`;
- `RENAME [COLUMN] a TO b`;
- `RENAME TO name`;
- `ALTER [COLUMN] name SET NOT NULL` or `DROP NOT NULL`.

The RENAME forms stand alone; the others can be several, separated by
commas. They are applied in order to the table's catalog row
(`alterTable`), and the statement does all or none, as any statement in its
transaction. DDL was already transactional, so an ALTER in a block rolls
back with it, and the catalog's version tells cached plans.

**No row is rewritten.** Rows are positional, and a row written before a
column was added has fewer values: the decoder reads the missing ones as
NULL (`decRowNeed` already did, rows with long texts included). So ADD
COLUMN costs one catalog write whatever the table's size. A column added
NOT NULL needs an empty table (23502 otherwise, as PostgreSQL without a
default), and SET NOT NULL scans for a NULL (23502). Both scans are reads
of the transaction: a NULL committed meanwhile by another session makes
the ALTER fail at commit (40001), as the test shows.

**Names.** A table renamed stays in its schema; its indexes' catalog rows,
which name their table, are rewritten. A renamed column is renamed in its
table's filtered indexes' predicates, which name columns. Index columns
are positions and need nothing. DROP NOT NULL on a key column is 42P16.

**Prepared statements.** A statement's result columns are described once,
and libpq describes again before each run, so the client sees new
columns. A client that runs it without describing would read rows by the
old description. Execute now refuses rows whose columns differ from those
last described, with PostgreSQL's 0A000 "cached plan must not change
result type". This covers a table dropped and made again with other
columns too, which went unchecked.

**Not supported yet**, each 0A000: constraints (ADD PRIMARY KEY, UNIQUE,
CHECK, FOREIGN KEY: a unique index can be created), DEFAULT (no column
defaults yet), ALTER INDEX. DROP COLUMN (built: 9.35), ALTER COLUMN TYPE
and SET SCHEMA are the next steps (9.4, item 13).

**Checked** by `exec_alter` and `wire_describe`. Planted, each caught:
- a column added twice;
- NOT NULL added over rows;
- index rows keeping the old table name;
- the old name kept;
- a table renamed to an index's name;
- a table renamed out of its schema;
- predicates keeping the old column name;
- SET NOT NULL over NULLs;
- any row taken as a NULL;
- DROP NOT NULL on the key;
- a column renamed to a name the table has;
- rows unlike the description sent.

The renames to a taken name were not caught at first; the test now tries
both.

### 9.35 DROP COLUMN

`DROP [COLUMN] [IF EXISTS] name [RESTRICT | CASCADE]`, one of ALTER
TABLE's actions (with the others, separated by commas).

**No row is rewritten.** As in PostgreSQL, a dropped column keeps its
place in the stored rows. A table that has dropped a column has
`Table.slots`, each column's place in a row, and `Table.width`, the
places a row has; both are in its catalog row, after its indexes (a
catalog row without them: column i at place i). Reads decode the places
and give the columns (`rowOf`). The columns a query uses are mapped to
places first (`placesNeeded`), so narrowed reads and large rows read in
part work as before. Writes put each column at its place and NULL at a
dropped one's (`encRowOf`), so a dropped value's space comes back as rows
are written again. A column added after a drop takes a new place: a
column added again under the dropped one's name is NULL in the old rows,
not their old values. A table that never dropped a column has no slots
and pays nothing.

**What goes with it.** Indexes on the column, and filtered ones whose
predicate names it, are dropped with it, as PostgreSQL's are; the others'
column numbers, and the key's, move down. The key's own columns cannot be
dropped (0A000): lexdb's tables need their key.

**Cost**, on real files, 200,000 rows of five columns, one dropped: a
scan's `sum` 53 to 57 ms, a filtered count 60 to 65 ms, a filter with
no rows 67 to 69 ms. That is the mapping, an array a row.

**Checked** by `exec_dropcol`: rows with long texts and short ones; each
column read alone; reads through an index on a column after the dropped
one, and backwards; the indexes dropped with it (their trees too) and
those kept, a unique one still enforced; a column added again under the
name; updates and inserts after the drop; a drop rolled back; two drops
in one statement; a key after the dropped column; the key's column, a
column that does not exist, IF EXISTS; after a reopen.

Planted, each caught:
- places not mapped to columns;
- rows written by column, not place;
- needed columns not mapped to places;
- a column added after a drop at the dropped place;
- the key's column not moved;
- indexes' columns not moved;
- an index on the column kept;
- a predicate naming it kept;
- places not saved;
- the width not read back;
- the key column dropped;
- a dropped index's tree kept.

The last was caught only after the test counted the store's trees.

Not done: the places are never compacted (a table that drops and adds
many columns keeps a NULL a place in each row written).

### 9.36 ALTER COLUMN TYPE

`ALTER [COLUMN] name [SET DATA] TYPE type [USING expr]`, one of ALTER
TABLE's actions. Several in one statement are done together, after the
statement's other actions, and USING sees the row as it was. USING may
use any of the row's columns; a subquery or an aggregate in it is refused
(0A000, 42803), as PostgreSQL does.

**Without USING**, only PostgreSQL's assignment casts among lexdb's types:
within a kind (int widths, numeric precision, varchar length), int to
numeric and back, and anything to text. Others (text to int, bool to
int) are 42804, naming the USING that would do it.

**A widening rewrites nothing**: int2 to int4 to int8, a varchar made
longer or text, numeric with more precision and the same scale (or
none). Its values are stored as they are, so only the catalog changes
(`widens`).

**Any other change rewrites the table** (`retype`), as PostgreSQL does.
The rows are read as the table stands, and each gets its new values
(USING, or the column) converted to the new type (`coerce`: 22P02,
22003, 22001 as an assignment). It is checked for NOT NULL and written
to a new tree; two rows whose keys become equal are 23505. Indexes on a
changed column, or whose predicate names one, are made again into new
trees (all of them when the key changes, since their entries hold it). A
unique one made equal is 23505. The old trees are dropped, and their pages
freed by checkpoints (9.32). It is one transaction: an error leaves the
table as it was, and a block's rollback undoes it. The rows are held in
memory, as an UPDATE's are, bounded by `max_statement_mem`.

**Cost**, on real files, 200,000 rows of five columns:

| | |
|---|---:|
| widen an int column to bigint | 5.6 ms |
| UPDATE of every row (for comparison) | 455 ms |
| a column to text, no index on it | 524 ms |
| an indexed column to text | 869 ms |
| the key, with USING | 914 ms |

**Checked** by `exec_retype`. Widenings leave the store's trees as they
were; a rewrite changes them, and their number stays the same (the old
ones dropped). Cases covered:
- int to text and back with USING, an index used after each;
- no automatic cast, bool to text;
- bad values (the statement undone);
- varchar shorter (22001) and longer;
- numeric rounding, to int, and overflow;
- the key to text and back, with another index used after;
- keys made equal;
- a unique index made equal;
- a filtered index whose predicate holds other rows under the new type;
- NOT NULL kept;
- USING with other columns;
- two changes at once;
- large values moved with their rows;
- a rollback, and a reopen.

Planted, each caught:
- every change taken as a widening, or none;
- a shorter varchar taken as one;
- every cast automatic;
- the old table tree kept;
- an old index tree kept;
- indexes not filled again;
- the key's change not felt by the other indexes;
- keys made equal not seen;
- unique indexes not checked;
- NOT NULL not checked;
- USING ignored;
- a filtered index naming the column not made again;
- values not converted.

Three were not caught at first. The test read the other index only after
the key was changed back, which made its stale entries right again. It
never used a filtered index whose rows change. And the unique-check
mutant did not compile.

### 9.37 SET SCHEMA, ALTER INDEX and ALTER SCHEMA

- `ALTER TABLE [IF EXISTS] name SET SCHEMA s`: the table moves with its
  indexes, their names kept. A table or index of any of those names
  already in `s` is 42P07 ("relation ... already exists in schema ..."),
  and a missing `s` is 3F000.
- `ALTER INDEX [IF EXISTS] name RENAME TO new`: in its schema; a name
  taken by a table or an index is 42P07.
- `ALTER SCHEMA name RENAME TO new`: its tables and indexes go with it.
  `public` cannot be renamed, since its names are kept unqualified (0A000);
  a name taken is 42P06, `pg_` names 42939.

Each moves catalog rows only (`moveTable`): the table's under its new key,
each index's, and the index rows' pointer to the table. No data moves; a
table's trees are named by number. All in the transaction, and the
catalog's version is bumped, as for other DDL.

**Checked** by `exec_rename`:
- a table moved, its index used under the new schema;
- names taken, by a table and by an index;
- a schema missing; a move to `public`;
- an index renamed, then renamed again through the search path;
- a schema renamed, its index used, and an insert;
- `public`, a taken name, a missing schema, a `pg_` name;
- a rollback, and a reopen.

After the moves, the old names can be made again: no catalog row is left
under them. Planted, each caught:
- the old table row kept;
- the old index rows kept;
- index rows naming the old table;
- indexes left in the old schema;
- a name taken not seen;
- no such schema not seen;
- an index renamed in its table's row only;
- an index's old row kept;
- an index renamed onto a taken name;
- a schema's tables not moved;
- the old schema row kept;
- a schema renamed onto one that exists.

The old index rows were not caught at first. The old index name being
free again is now checked.

### 9.38 Column defaults

**Where.**
- `DEFAULT expr` in CREATE TABLE and in ALTER TABLE ADD COLUMN;
- `ALTER [COLUMN] c SET DEFAULT expr` and `DROP DEFAULT`;
- `DEFAULT` as a value in INSERT's VALUES and in UPDATE's SET;
- `INSERT ... DEFAULT VALUES`.

A column an INSERT leaves out, or one written DEFAULT, takes its default;
with none, NULL. A NULL written stays NULL. INSERT ... SELECT fills the
columns it leaves out the same way.

**The expression** is parsed as PostgreSQL's `b_expr` is, so that
`DEFAULT 1 NOT NULL` parses: arithmetic, `||`, casts, calls, and
anything in parentheses (`catExpr`). It may not use a column (0A000), a
subquery (0A000), an aggregate (42803) or a parameter (42P02). It is
kept as its text in the table's catalog row, with the column.

**Checked when made.** lexdb has no volatile function (no `random()` or
`now()` yet), so a default's value is the same whenever it is made. Its
value is made, of the column's type, when the default is set. A bad one
(`'abc'` for an int, an overflow) fails then, not at each INSERT. A
statement makes each default once, for all its rows (`defaultsOf`).

**ADD COLUMN ... DEFAULT rewrites no row**, as in PostgreSQL 11 and later.
The value is kept with the column as its *missing value*: what rows
written before the column was added read for it. The row decoder gives
it for a place a row does not have (`placesMissing`, by place, so after
a DROP COLUMN too), and so do narrowed reads. An index made later gets
it, and so does a row updated (written whole). SET DEFAULT and DROP
DEFAULT change new rows only: the rows there keep the value they had. A
NOT NULL column may be added over rows when its default is not NULL.

**Type changes.** A default must be of the column's new type, or the
ALTER fails. A rewrite writes every row whole, the missing values with
them, and then no column has one.

**In the catalog row**, after the places (9.35), which are written, empty,
when there are defaults: a byte per column (1: a default, 2: a missing
value), the default's text, the missing value encoded as a row of one.

**Checked** by `exec_default`:
- each kind of type, with expressions;
- columns left out, DEFAULT in VALUES, DEFAULT VALUES, INSERT ... SELECT;
- SET c = DEFAULT, with and without a default;
- the six errors at CREATE;
- parsing next to NOT NULL, NULL and PRIMARY KEY;
- ADD COLUMN ... DEFAULT over short rows and a row with a long text, read
  whole, alone, in a WHERE, and by an index made after;
- NOT NULL with a default;
- SET and DROP DEFAULT (the old rows unchanged);
- after a dropped column;
- a type change refused by the default, and one that rewrites;
- a rollback, and a reopen.

Planted, each caught:
- old rows reading NULL;
- ADD's default not kept as the missing value;
- SET DEFAULT changing the rows there;
- columns left out NULL;
- DEFAULT in VALUES taken as NULL;
- SET c = DEFAULT ignored;
- defaults not saved;
- a column referenced in a default;
- missing values by column, not by place;
- NOT NULL refused over rows despite a default;
- a default not checked for a new type;
- a default not converted to the column's type.

Not done: volatile defaults (`now()`, `nextval()`, `gen_random_uuid()`)
wait for those functions. When they come, ADD COLUMN with one must
rewrite the rows, and the default must be made per row.

### 9.39 UNIQUE constraints

**Where.**
- In CREATE TABLE: `UNIQUE` on a column, `UNIQUE (a, b)` among the
  columns, either after `CONSTRAINT name`.
- `ALTER TABLE ADD [CONSTRAINT name] UNIQUE (cols)`.
- `ALTER TABLE DROP CONSTRAINT [IF EXISTS] name`.

`NULLS DISTINCT` (the default) is accepted, `NULLS NOT DISTINCT` is 0A000.
`CONSTRAINT name` before NOT NULL, DEFAULT or PRIMARY KEY is accepted, and
the name is not kept.

**As in PostgreSQL, a unique constraint is a unique index the constraint
owns**, of the same name, in the table's schema. `Index.con` marks it,
saved as bit 4 of the index's flags byte; the flags are now read as bits.
The index enforces it and the planner uses it, as any unique index. NULLs
are not equal, and the violation message names the constraint (23505).
DROP CONSTRAINT drops the index. DROP INDEX of it is 2BP01 ("constraint
... requires it"). What happens to indexes happens to it: DROP COLUMN of
one of its columns drops it, a type change rebuilds it, and renames and
SET SCHEMA move it.

**Names** are made as PostgreSQL makes them: the table, the columns and
`key`, joined by `_` and cut to 63 bytes, with 1, 2, ... added while the
name is taken by a relation in the schema or a constraint of the table
(`makeName`). A name given and taken is 42P07 (a relation's) or 42710
(the table's constraint's).

**ADD UNIQUE checks the rows there** as CREATE UNIQUE INDEX does (23505,
"could not create unique index"), through the same code (`addIndex`, now
shared).

**Checked** by `exec_unique`:
- violations naming each kind of constraint;
- several NULLs;
- updates;
- names made around a taken one, and a name given twice;
- ADD over duplicated rows and then without;
- the planner using it;
- DROP INDEX refused, DROP CONSTRAINT (its tree dropped);
- a constraint missing, IF EXISTS, the key's name (0A000);
- DROP COLUMN, a rename, SET SCHEMA;
- a rollback;
- bad columns, and a reopen.

Planted, each caught:
- the flag not saved, or not read;
- the index not unique;
- names made without a number;
- a taken name not skipped;
- DROP INDEX allowed;
- DROP CONSTRAINT leaving the index's tree (caught once the test counted
  the store's trees);
- columns twice;
- CREATE's constraints dropped;
- rows not checked when added;
- a constraint name given twice.

### 9.40 CHECK constraints

**Where.**
- In CREATE TABLE: `CHECK (expr)` on a column or among the columns, either
  after `CONSTRAINT name`.
- `ALTER TABLE ADD [CONSTRAINT name] CHECK (expr)`; DROP CONSTRAINT (9.39).

`NO INHERIT` is accepted (there is no inheritance). `NOT VALID` is 0A000:
the rows there are always checked.

**The rule is SQL's: a row passes unless the expression is false.** NULL
passes. Every row written is checked (`checkChecks`): INSERT (VALUES,
SELECT, DEFAULT VALUES), UPDATE, and a type change's rewrite. A violation
is 23514 "new row for relation ... violates check constraint ...".
ADD CHECK reads the rows there first (23514 "... is violated by some
row").

**When made**, refused:
- a column not the table's (42703);
- a subquery (0A000) or a parameter (42P02), by the parser;
- an aggregate (42803);
- an expression not boolean (42804). There is no type of an expression
  without a row, so it is evaluated on a row of zeros ('' for text,
  false, 0); errors other than 42804 there are let be.

**Names** are made as PostgreSQL makes them (`makeName`): a column's check
is `t_col_check`; a table's is named for its column when it names one, and
is `t_check` otherwise. A number is added while the name is another
constraint's of the table. A check is not a relation, so relations' names
do not count.

**Kept** in the table's catalog row, after the defaults section: a count,
then each check's name and expression text (`exprText`, parsed again on
reading). RENAME COLUMN renames in it. DROP COLUMN drops the checks naming
the column, as PostgreSQL does.

**Cost.** Each check is evaluated by walking its expression for each row.
100K rows in 1000-row INSERTs into a real file: 439 ms without checks,
550 ms with three (about 0.4 µs per check per row; parsing the VALUES is
the larger cost). One-row statements: 3%, the commit's fdatasync being
most of it.

Measuring this first ran on the simulated disk, which took 45 ms per
commit whatever the rows. Its flush copies the whole file, one byte at a
time, to model what a crash keeps. Benchmarks must use a real file.

**Checked** by `exec_check`:
- each kind of check violated (a column's, a named one, a table's, a
  function, IN, OR);
- NULL passing;
- names made and their numbers;
- INSERT ... SELECT, DEFAULT VALUES, UPDATE (the row unchanged);
- ADD over violating rows and then without;
- DROP CONSTRAINT;
- errors when made;
- RENAME COLUMN, DROP COLUMN, a type change;
- a rollback, and a reopen.

Planted, each caught:
- INSERT, UPDATE or the rewrite not checked;
- NULL failing;
- the rows there not checked;
- checks not saved;
- RENAME COLUMN or DROP COLUMN leaving checks;
- check names not compared;
- a table's one-column check named `t_check`;
- an unknown column, an aggregate or a non-boolean allowed;
- DROP CONSTRAINT doing nothing.

### 9.41 Foreign keys

**Where.**
- In CREATE TABLE: `REFERENCES t [(cols)]` on a column, `FOREIGN KEY
  (cols) REFERENCES t [(cols)]` among the columns, either after
  `CONSTRAINT name`. Without columns, t's primary key.
- `ALTER TABLE ADD [CONSTRAINT name] FOREIGN KEY ...`, which checks the
  rows there; DROP CONSTRAINT.
- `ON DELETE` and `ON UPDATE` with NO ACTION (the default) or RESTRICT.
  CASCADE, SET NULL and SET DEFAULT are parsed and refused (0A000) until
  the next step.
- MATCH SIMPLE, NOT DEFERRABLE and INITIALLY IMMEDIATE are accepted.
  MATCH FULL and PARTIAL, DEFERRABLE and INITIALLY DEFERRED are 0A000.

**When made**, as PostgreSQL:
- the referenced columns must be the primary key or a unique index that is
  not filtered (unique constraint or index), in any order (42830);
- as many columns on each side (42830);
- each pair of the same kind of type: the key is looked up by its encoded
  value, equal for int and bigint or for numerics of other scales (42804);
- columns missing (42703) or twice (42701);
- a name taken (42710).

Names are made as PostgreSQL makes them: `t_col_fkey`.

**Kept** in both catalog rows, after the checks: the referencing table's
`fks`, each with its name, columns, referenced table's catalog key and
columns (by name) and actions; and the referenced table's `refBy`, the
tables referencing it (itself among them if so). A statement on either
table finds the other through them, and `fkTables` loads the tables a
statement needs once. A table with neither does no foreign-key work.

**Checked, as PostgreSQL checks them:**
- *A row written to the referencing table* (INSERT, UPDATE of the key's
  columns): a NULL in the key's columns references nothing (MATCH SIMPLE).
  Otherwise the key is looked up in the referenced table, through its
  primary key or the unique index (`parentHas`). A key not there may be
  inserted later in the same statement (a table referencing itself, a
  child row before its parent), so it is looked up again at the
  statement's end (`fkFinish`), then refused (23503 "... is not present
  in table ...").
- *A referenced key deleted or changed:* the rows referencing it are
  looked for (`referenced`) through the referencing table's primary key or
  an index starting with the key's columns; failing both, the whole table
  is read. With rows found, both look again at the statement's end (23503
  "... is still referenced from table ..."). By then the rows referencing
  it may be gone: a table referencing itself can be emptied with one
  DELETE. NO ACTION also lets the key be if it is back by then; RESTRICT
  does not. (First built with RESTRICT refusing at once; PostgreSQL checks
  both at the statement's end, so 9.42 made it so.)
- *Two transactions racing* (a parent deleted while a child referencing it
  is inserted) are caught by serializable validation: the insert read the
  parent's row.

**What depends on a foreign key:**
- *DROP TABLE of a referenced table* is 2BP01 unless CASCADE (new to DROP
  TABLE), which drops the foreign keys referencing it. Dropping the
  referencing table removes it from the referenced table's list.
- *DROP SCHEMA ... CASCADE* does the same for each table.
- *DROP COLUMN:* the table's own foreign keys on the column are dropped
  (as PostgreSQL's are). A column other tables reference is 2BP01 unless
  CASCADE.
- *DROP CONSTRAINT or DROP INDEX of a unique key* a foreign key needs, with
  no other unique key of those columns, is 2BP01. DROP CONSTRAINT ...
  CASCADE drops the foreign key too.
- *RENAME COLUMN, RENAME TO, SET SCHEMA and ALTER SCHEMA RENAME* rewrite
  the names in the other tables' rows (`renameFkCol`, `relink`).
- *A type change* of a column in a foreign key, on either side, is 0A000:
  drop the constraint first.

**Cost**, on a real file:

| Operation | Time |
|---|---:|
| 100K rows in 1000-row INSERTs, no key | 317 ms |
| Same, with a foreign key | 386 ms (0.7 µs a row, one lookup) |
| Delete of a parent row, no referencing table | 1.06 ms (the commit's fdatasync) |
| Same, 100K referencing rows, an index on the key's column | 1.05 ms |
| Same, 100K referencing rows, no index | 19.9 ms (every row read) |

As in PostgreSQL, an index on the referencing columns is the user's to
make.

**Checked** by `exec_fkey`:
- missing keys, present keys, NULLs, a unique key referenced, updates;
- deletes and key changes, referenced and not;
- a table referencing itself (a parent later in the statement, the whole
  table deleted); RESTRICT against NO ACTION;
- ADD over violating rows and then without;
- errors when made;
- the unique key, an index, a table and columns that keys need, with and
  without CASCADE;
- renames, moves, a schema renamed, with the keys checked under the new
  names;
- type changes refused;
- two sessions racing;
- a rollback;
- a dropped key's table no longer named;
- a reopen.

Planted, each caught:
- INSERT, UPDATE (either side) or DELETE not checked;
- the statement's end not checked, or a missing key let through there;
- NO ACTION as RESTRICT and the reverse;
- NULLs looked up;
- foreign keys or `refBy` not saved;
- the rows there not checked;
- a unique key always found;
- DROP CONSTRAINT, DROP INDEX or DROP TABLE of what a key needs allowed;
- a dropped table or key still named;
- renames not carried to the other table (table, column), caught once the
  test checked the keys while the columns were renamed;
- a type change allowed;
- a dropped column's own key kept, or a referenced column dropped;
- names, types or the referenced key not compared.

### 9.42 Foreign key actions

`ON DELETE` and `ON UPDATE` take CASCADE, SET NULL and SET DEFAULT too.
`SET NULL (cols)` and `SET DEFAULT (cols)` remain 0A000.

**At the statement's end, in order, as PostgreSQL's triggers run.** A row
deleted or changed in a referenced table queues what its key's going
does, in the statement's queue (`FkLater`):
- FK_DELETE: ON DELETE CASCADE;
- FK_SET: SET NULL, SET DEFAULT, ON UPDATE CASCADE, with the new key;
- FK_GONE: NO ACTION and RESTRICT, queued only when rows reference the key
  now;
- FK_MISSING, from 9.41: a key a row was written with that was not there.

`fkFinish` runs the queue from its front. For DELETE and SET it reads the
rows referencing the key *then* and deletes them (`delRow`) or sets the
key's columns (`updRow`). Those writes queue their own work behind, so
chains of tables and tables referencing themselves are followed to their
end without recursion.

Running last is what PostgreSQL does, and it decides what a statement
sees of its own rows:
- `DELETE FROM tree WHERE id IN (1, 2)` with 2 under 1 deletes both
  (DELETE 2) before the cascade looks;
- an UPDATE's rows are all written before a cascade sets the rows
  referencing them.

**A row an action writes is a row written.** The same code as UPDATE and
DELETE writes it (`updRow` and `delRow`, now shared):
- NOT NULL (SET NULL on a NOT NULL column: 23502);
- CHECK constraints;
- the primary key and unique indexes;
- the table's indexes kept;
- its own foreign keys: a SET DEFAULT whose default is not in the
  referenced table is 23503;
- the tables referencing it in turn.

Any error undoes the whole statement, cascades included.

**Tables loaded.** `fkTables` loads the tables a statement needs once:
those referencing a table an action writes, and their referenced tables,
followed until no new table is written.

**Cost**, on a real file: deleting 100 parents, which cascades to 10K
child rows through an index on the child's key column, took 57 ms. The
same rows deleted by hand in one transaction, without the foreign key,
took 51 ms.

**Checked** by `exec_fkaction`:
- ON DELETE CASCADE three tables deep, the child's index after;
- SET NULL, and on a NOT NULL column (all undone);
- SET DEFAULT, and a default not in the referenced table;
- ON UPDATE CASCADE from a primary key and a unique key, with the index
  read after;
- ON UPDATE SET NULL;
- a CHECK and a unique key violated by an action;
- a table referencing itself: a subtree deleted, two rows of one branch,
  a key renumbered;
- a cascade with NO ACTION on the same key (all undone);
- a rollback, and a reopen.

`exec_fkey` now checks RESTRICT against NO ACTION where they differ: a key
changed and back in one UPDATE.

Planted, each caught:
- the cascade not done, or not followed from the deleted rows;
- the rows an action writes not checked, or their foreign keys not;
- their indexes not kept;
- SET NULL setting nothing;
- ON UPDATE CASCADE keeping the old key;
- ON UPDATE taking ON DELETE's action;
- NO ACTION never letting a key back, RESTRICT letting it;
- the queue not run to its end;
- the tables actions write not followed;
- RESTRICT refusing at once.

### 9.43 Sequences, SERIAL and identity columns

**What is built.**
- `CREATE SEQUENCE [IF NOT EXISTS] name` with AS, INCREMENT [BY],
  MINVALUE / NO MINVALUE, MAXVALUE / NO MAXVALUE, START [WITH], CACHE,
  [NO] CYCLE and OWNED BY table.column / NONE. PostgreSQL's defaults and
  checks apply (22023).
- `ALTER SEQUENCE` with the same options and RESTART [[WITH] n].
  RENAME, SET SCHEMA and OWNER are 0A000.
- `DROP SEQUENCE [IF EXISTS] ... [CASCADE]`.
- `nextval`, `currval`, `setval(name, v [, is_called])` and `lastval`, with
  PostgreSQL's errors: 55000 for a value not yet defined in the session,
  2200H for a sequence at its end, 22003 for setval out of bounds. A name
  is written as PostgreSQL takes it: 'name', 'Schema.name', '"Quoted"', or
  'name'::regclass (regclass is text here).
- `serial`, `bigserial` and `smallserial` (and serial2/4/8).
- `GENERATED ALWAYS | BY DEFAULT AS IDENTITY [(options)]`, in CREATE TABLE
  and ADD COLUMN.
- INSERT's `OVERRIDING SYSTEM VALUE` and `OVERRIDING USER VALUE`.
- `DEFAULT nextval('s')` and other defaults calling sequence functions,
  evaluated for each row.

**A sequence** is a catalog row of its own, `"\x04" + key`, in the
relations' namespace: a table, an index or a sequence may not share a name
(42P07; `relExists` checks all three). The row holds its definition
(`Seq`), changed only by DDL in the DDL's transaction, and an id made when
it is created (the catalog version and the time). The id names its values,
so a sequence dropped and made again starts afresh.

**Its values are outside transactions, as PostgreSQL's.** A value taken in
a transaction that rolls back is not given again, and two sessions taking
values never conflict. Kept as an ordinary row, every two concurrent
inserts would conflict under serializable validation.

They are handed out from the session memo (`lexdb_memo`, reached as
`Store.memo`: a map kept while the store is open, outside any transaction)
a block at a time. Before a block's first value is given, its last is
written (`seqWrite`) to the sequences' tree, in a transaction of its own.
The tree is made by `bootstrap`, its id under the catalog key "\x02seqs".
It is not the catalog, whose writes make the wire describe statements
again.

A block is max(CACHE, 32) values. Opened again, or after a crash, a
sequence goes on after the last block written, skipping what was left of
it, as PostgreSQL skips the values it logged ahead.

**The block's write does not wait for the disk** (`Store.commitAhead`,
new). It is applied and in the log ahead of every commit after it, and the
log is made durable in order. So no transaction using its values can be
durable before it is.

Measured: with a separate durable commit per block, inserting 100K serial
rows took 3.4 s against 0.31 s with ids given, one fdatasync per 32
values. Without waiting it takes 0.35 s, and 100K nextval calls take
159 ms (1.6 µs each).

A crash may let a value seen by a transaction that never committed be
given again. That is PostgreSQL's behaviour too: nothing durable used it.
`exec_seqcrash` crashes the simulated disk 120 times at random commits and
checks that every committed row is there and that no id is given again.

**Evaluation.** An expression is evaluated without the store, and a
sequence made earlier in the open transaction is seen only through that
transaction. So:
- the parser notes the names nextval, currval and setval calls give as
  literals (`Stmt.seqNames`);
- the statement's start (`execIn`, `bindSeqs`) looks them up in its
  transaction and keeps them in the memo under the session and a
  statement number;
- evaluation (`seqCall`) finds them there through `Env.seq`: the store's
  handle and the session's id. Transactions carry the id (`Txn.sess`, as
  they carry the search path).

A name not bound by its statement (a non-literal argument) is 0A000.
Where `Env.seq` is none (CHECK, index predicates, constant folding), the
functions are 0A000, so a call is never folded into a constant. currval
and lastval are per session, in the memo.

**Defaults.** `defaultsOf` now returns, per column:
- a value;
- its own sequence (`ColDef.seq`, the sequence's key: serial and identity
  columns);
- or a default calling sequence functions, evaluated per row (its names
  bound like a statement's).

`defAt` gives a row's default. A sequence's value is taken only for the
columns a row leaves out, as in PostgreSQL. INSERT's VALUES with DEFAULT,
UPDATE SET c = DEFAULT and the SET DEFAULT action go through it.
`ColDef.identity` and `ColDef.seq` are kept in the catalog's defaults
section (flag 4).

**Identity:**
- GENERATED ALWAYS refuses a value given (428C9) unless OVERRIDING SYSTEM
  VALUE;
- UPDATE may set it only to DEFAULT (428C9);
- OVERRIDING USER VALUE gives identity columns their defaults;
- SET DEFAULT and DROP DEFAULT of an identity column are 42601.

For a serial column they replace the sequence's default; the sequence
stays, owned by the column.

**A column's sequence** is made named `table_column_seq` (a number added
while the name is taken), in the table's schema, of the column's type,
owned by the column. It goes with its column:
- DROP TABLE and DROP COLUMN drop it (any sequence OWNED BY them);
- DROP SEQUENCE of it is 2BP01 unless CASCADE, which drops the column's
  default;
- renames of the table or the column change its owner;
- SET SCHEMA moves it with the table;
- ALTER SCHEMA RENAME moves every sequence in the schema;
- a type change of the column to a non-integer is 0A000.

**Not done:**
- ADD COLUMN with a sequence's default on a table with rows is 0A000
  (PostgreSQL rewrites the table). Done in 9.117.
- A non-owned sequence renamed or moved breaks the defaults naming it as
  text (PostgreSQL binds them by OID). RENAME and SET SCHEMA came in 9.117,
  and the defaults naming it follow it.
- RESTART takes effect at once, even if its transaction rolls back.
- nextval runs in READ ONLY transactions (PostgreSQL refuses).
- After ALTER SEQUENCE, the next value follows the last given in this
  store's life, else the last block written.

**Checked** by `exec_seq` (20 lines) and `exec_seqcrash`. Planted, each
caught:
- the block not written first, values not reloaded after it, blocks of
  one, a block written short (by the crash test);
- bounds not checked;
- cycling to the start, not the minimum (caught once the test's sequence
  started above its minimum);
- setval's is_called ignored;
- currval not kept, or kept per store not per session;
- a name's binding used by a later statement (caught once the test used a
  non-literal name);
- explicit values taking a sequence's value too;
- ALWAYS not enforced on INSERT or UPDATE;
- OVERRIDING USER VALUE ignored;
- column sequences not saved;
- owned sequences not dropped, their owner not renamed, not moved;
- DROP SEQUENCE of a column's allowed;
- sequences' names free for tables;
- ALTER INCREMENT going on from the block's end;
- ADD COLUMN serial on rows.

**Tests now run natively.** The test runner built every program through
gcc (its cached C build), which took several minutes for the suite and
timed out under load. With `LXL_NOCACHE=1` it calls `lxlc src -o out`,
the native backend: 10 s for the suite. The C build is for profiling only.

### 9.44 RETURNING

**What is built.** `INSERT ... RETURNING`, `UPDATE ... RETURNING` and
`DELETE ... RETURNING`, with a SELECT's item list: `*`, `t.*`,
expressions, aliases and subqueries. INSERT's every form takes it: VALUES,
DEFAULT VALUES and SELECT. An INSERT or UPDATE returns its rows as
written, so defaults, sequences' values and coerced types show; a DELETE
returns the rows as they were. The command tag stays the statement's
(`INSERT 0 n`), and clients read the count from it as before.

**How.** The parser's item list is now one function (`itemList`) for
SELECT and RETURNING. A DML statement keeps its RETURNING items in
`Stmt.items`, which it did not use. `returning` is now a reserved word, so
`INSERT ... SELECT x FROM u RETURNING id` does not take it as an alias.

In the executor, `itemCols` (SELECT's `selectCols`, generalized) resolves
the items over the table's columns. A `Ret` collects a row of values per
row written (`retAdd`, through `evalX`, so correlated subqueries work),
and `retRes` makes the result.
- UPDATE and DELETE already have a query over their table.
- INSERT builds one over its table only when it has RETURNING. Its VALUES
  are then resolved with no columns visible, as before, so `VALUES (t.v)`
  is still 42P01 and a plain INSERT keeps its old path. `insertOne` now
  returns the row it wrote.
- An aggregate in RETURNING is 42803 even on no rows.

A subquery in RETURNING runs before the statement's writes, unless it is
correlated. So it sees the table as the statement began, as PostgreSQL's
snapshot does.

**The wire.** Describe asked whether a statement was a SELECT or SHOW, and
sent NoData for anything else. libpq and Lexell's client then refused the
DataRows of an `INSERT ... RETURNING` ("a DataRow before a
RowDescription"). `lexdb_exec.returnsRows` now decides, for EXPLAIN too,
which had the same gap. `describe` gives RETURNING's columns.
`wire_client` reads serial ids back through the extended protocol.

**Measured** with 100K serial rows in 100 INSERTs: 0.34-0.37 s, and
0.37-0.39 s with `RETURNING id`. A 100K-row UPDATE: 189 ms, and 223 ms
returning two columns.

**Not done:**
- Data-modifying statements in WITH: `WITH x AS (INSERT ... RETURNING)
  SELECT ...` is a syntax error.
- `INSERT ... ON CONFLICT`.
- RETURNING's values are evaluated after all of an INSERT's rows are
  written, not as each is. Only a volatile function in RETURNING could
  tell.

**Checked** by `exec_returning` (13 lines) and `wire_client`. Planted,
each caught:
- UPDATE returning nothing, or the old rows;
- DELETE returning nothing;
- INSERT ... SELECT or VALUES keeping no rows;
- INSERT returning the values given rather than the row written;
- aggregates allowed (caught once the test had one on no rows);
- the rows flag lost;
- the tag replaced;
- `*` refused;
- RETURNING not described, at the wire or by `describe`;
- VALUES left unresolved with RETURNING (caught once the test had
  `VALUES (t.v)`).

### 9.45 COPY

**What is built.**
- `COPY table [(cols)] FROM STDIN`, `COPY table [(cols)] TO STDOUT` and
  `COPY (SELECT ...) TO STDOUT`.
- Options in both forms PostgreSQL takes:
  - `WITH (FORMAT text|csv, DELIMITER, NULL, HEADER, QUOTE, ESCAPE,
    ENCODING 'utf8', FREEZE, FORCE_QUOTE, FORCE_NOT_NULL, FORCE_NULL)`;
  - the old `[BINARY] [DELIMITER [AS] 'c'] [NULL [AS] 's'] [CSV [HEADER]
    [QUOTE ...] [ESCAPE ...] [FORCE QUOTE ...] [FORCE NOT NULL ...]]`.
- The lexer now takes `E'...'` strings, with their backslash escapes
  (`lexdb_sql.unescape`, shared with COPY's text format), for `DELIMITER
  E'\t'`.

**Checked against PostgreSQL 16 itself.** A scratch cluster
(`initdb` and `postgres` from /usr/lib/postgresql/16) ran the same psql
scripts as lexdb, and the outputs were diffed. They covered:
- every escape both ways;
- `\N` and NULL strings;
- CSV quoting, doubled quotes, other escapes and newlines in fields;
- headers, end markers and the FORCE options;
- the errors and their CONTEXT lines.

They agree byte for byte, except that a duplicate key's DETAIL stays in
lexdb's message, as it does for INSERT. A 1M-row dump through psql's
`\copy` is identical to PostgreSQL's.

**The text format.**
- Fields are split by the delimiter (tab by default).
- `\b \f \n \r \t \v`, `\ooo` octal and `\xhh` hex escapes; any other
  `\c` is c.
- NULL is the NULL string (`\N`), compared before the escapes are undone.
- A line `\.` ends the data.
- Written out: backslash, newline, carriage return, tab and the other
  control characters escaped, and the delimiter after a backslash.

**CSV.**
- Fields are quoted with QUOTE; inside quotes, ESCAPE (QUOTE by default)
  writes a quote or itself, and newlines are data.
- An unquoted field equal to the NULL string ('' by default) is NULL; a
  quoted empty field is an empty string.
- Written out, a field is quoted if it holds the delimiter, the quote or a
  newline, equals the NULL string, or is `\.` alone on its line.
- FORCE_QUOTE quotes a column's non-NULL values; FORCE_NOT_NULL never
  reads a column as NULL; FORCE_NULL reads a quoted NULL string as NULL.

**One statement.** The wire collects the client's CopyData until CopyDone,
then runs the COPY with it (`Session.copyIn`, `CopyInput`). It is then a
statement like any other: retried whole on a commit conflict, all or
nothing, inside a transaction block or not.
- `Session.run` of a COPY FROM checks the table and its columns and
  returns `Res.copy = COPY_IN`. The wire then sends CopyInResponse. A
  wrong table is an error before any data is asked for, as in PostgreSQL;
  psql then reads the rest of its script as the data it would have sent,
  as it does with PostgreSQL.
- Rows go through `insertOne`, as INSERT's do: defaults, sequences,
  NOT NULL, CHECK, unique keys, foreign keys (at the end) and indexes.
  Identity columns take the values given, as PostgreSQL's COPY does.
- Each value is turned to its column's type before the insert, so an
  error names the column: CONTEXT `COPY t, line 2, column n: "x"`.
- `DbErr` has a new `context` field, sent as the ErrorResponse's W
  field.
- A CopyFail is 57014. A message other than CopyData, CopyDone, CopyFail,
  Flush or Sync is 08P01. Flush and Sync in the middle are ignored, so the
  extended protocol's Sync, sent before the data, does no harm.
- COPY TO runs its query on a snapshot, as SELECT does. It returns
  `COPY_OUT` with the lines as rows, which the wire sends as a CopyData
  each between CopyOutResponse and CopyDone.
- A read-only block refuses COPY FROM (25006) and allows COPY TO.

**Measured** with 100K rows of three columns, in the executor:

| Operation | Time |
|---|---|
| 100 INSERTs of 1000 rows | 341-361 ms |
| COPY FROM | 167-202 ms |
| COPY TO | 61-92 ms |
| The same SELECT alone | 58-61 ms |

COPY TO's cost is its query's. Through psql with 1M rows (22 MB):

| | PostgreSQL 16 | lexdb |
|---|---|---|
| `\copy from` | 0.89 s | 1.84 s |
| `\copy to`, warm | 0.19 s | 0.66-0.72 s |

The difference is the executor's per-row cost: insertOne, about 1.7 µs a
row, and the scan, about 0.6 µs. That is item 11's work (batches), not
COPY's.

A profile of the server's dump (the C build) showed:
- a third of the samples were the runtime's idle threads spinning;
- the rest spread thin, libc's copying the largest share.

Each line was copied four times on its way out. The wire now writes
CopyData and DataRow messages straight into its output buffer. In an A/B
of three runs each, alternating, the dump went from 0.70-0.75 s to
0.66-0.72 s and a 1M-row SELECT from 1.02-1.04 s to 0.98-1.05 s: small,
but it is less code.

**Memory, measured.** Loading 1M rows peaked at 546 MB, and 251 MB were
left (the 128 MB cache and the allocator's). The transaction holds every
row's writes until it commits, as a 1M-row INSERT's would; the input
held whole adds 22 MB (its buffer a little more). Dumping 1M rows peaked
at 1006 MB, as `SELECT *` does (1055 MB): results are made whole before
they are sent.

**Not done:**
- Streaming: results sent as they are made, and a large COPY FROM
  committed in parts. Both are matters of the executor and the store,
  not COPY's syntax. (COPY TO is sent as it runs since 9.84.)
- The binary format (0A000).
- Files and programs on the server (0A000: psql's `\copy` reads and
  writes the client's).
- `WHERE`, `ON_ERROR`, `DEFAULT` and `HEADER MATCH`.
- Mixed newlines: lexdb takes `\r\n` and `\n` in one input, where
  PostgreSQL fixes the newline from the first line and refuses the other.
  A lone `\r` as the newline is not taken.
- A duplicate key's DETAIL is part of the message, for INSERT too.

**Checked** by:
- `exec_copy` (25 lines), through the session;
- `wire_copy` (10 lines), raw protocol messages both ways, in both query
  protocols;
- the psql scripts above, against PostgreSQL (not in the suite: they need
  the PostgreSQL server).

Planted (39), each caught but one:
- in the text format: escapes not undone; NULL compared after undoing
  them; `\r\n` kept; no end marker; header not skipped; the default
  delimiter a comma;
- in CSV: a doubled quote not one; a quoted newline (and `\r\n`) ending
  the record; an unterminated field accepted; FORCE_NOT_NULL or
  FORCE_NULL ignored; CSV's NULL not ''; the escape not the quote;
- in checks and errors: missing or extra data accepted; no column in the
  context; duplicate columns allowed; the binary format, files, or a long
  delimiter accepted;
- in writing rows: foreign keys not checked at the end; the client's
  CopyFail ignored; a read-only block allowing COPY FROM;
- in writing out: no escaping; the delimiter not escaped; quotes not
  doubled; commas not quoted; FORCE_QUOTE ignored; no header; the tag
  counting the header;
- in escapes: octal and hex read wrongly;
- at the wire: CopyData dropped; Sync ending the copy; no CopyDone; the
  column count wrong; the extended protocol's COPY not run; no CONTEXT
  field.

Seven survived the first run. The tests then gained a quoted empty field,
`\r\n` CSV, values holding the delimiter, quote and comma, a header's
tag, the delimiter `||`, and CONTEXT at the wire. The one left, a quoted
empty field read as NULL by its unquoted branch, is equivalent: an
unquoted field's raw and decoded text are the same.

### 9.46 Window functions

**What is built.** `f(args) OVER (...)`, `OVER name`, and `WINDOW name AS
(...)`.
- **Specs:** `[name] [PARTITION BY ...] [ORDER BY ... [ASC | DESC] [NULLS
  FIRST | LAST]] [frame]`.
- **Frames:** `{ROWS | RANGE | GROUPS} [BETWEEN] bound [AND bound]
  [EXCLUDE CURRENT ROW | GROUP | TIES | NO OTHERS]`, the bounds UNBOUNDED,
  n PRECEDING, CURRENT ROW and n FOLLOWING. RANGE offsets are over a
  number.
- **Ranking functions:** row_number, rank, dense_rank, percent_rank,
  cume_dist, ntile.
- **Value functions:** lag and lead (an offset and a default),
  first_value, last_value, nth_value.
- **Aggregates:** every aggregate (count, sum, avg, min, max, string_agg,
  bool_and, bool_or, the variances), FILTER included.
- **Where they may be:** in the select list and ORDER BY, over a grouped
  query's groups (`rank() OVER (ORDER BY sum(x))`, `sum(sum(x)) OVER ()`),
  in subqueries and CTEs.
- **ORDER BY ... NULLS FIRST / LAST**, which SELECT lacked: it is now in
  ORDER BY too. An index serves an order only when its NULLs go where the
  index keeps them.

**Checked against PostgreSQL 16 itself.** Two psql scripts (about 70
queries with the errors) ran on a scratch PostgreSQL and on lexdb, and
the outputs were diffed. They agree but for:
- the order of peers, which is unspecified;
- percent_rank and cume_dist, float8 in PostgreSQL. lexdb has no float
  type, so they are numeric, shown without trailing zeros (as float8 is
  shown); 8/9 is 0.8888888888888889 where float8 gives ...888;
- a duplicate key's DETAIL (as for INSERT, 9.45);
- PostgreSQL's LINE and position lines in errors.

`exec_window`'s expected lines for its queries are PostgreSQL's own
output (psql -At).

**How.**
- **The parser.** A call followed by OVER becomes `Call("#win", [Lit(i),
  the call])`, and its definition goes to `Stmt.wins[i]` (`WinDef`). The
  call is kept inside the `#win` so that the column has its function's
  name and type before planning (exprName, exprOid). Window calls are
  scoped to their SELECT, as subqueries are: wherever the parser moves
  `p.subs` it moves `p.wins`. WINDOW's definitions go to `Stmt.windows`.
  `window` is now reserved.
- **Planning (planSelect).**
  - `mergeWin` applies a named window by PostgreSQL's rules: `OVER w` is
    w as it is; `OVER (w ...)` takes its partitions and order, and may add
    an order and a frame.
  - Window calls are 42P20 in WHERE, GROUP BY, HAVING, JOIN conditions,
    window definitions, other window calls, and INSERT, UPDATE, DELETE and
    RETURNING; 42803 in aggregates.
  - The select list's and ORDER BY's `#win` become marks, so that a
    window's own aggregate is not taken for the query's. In a grouped
    query, a window's arguments, partitions and order then go through
    `collectAggs` (their aggregates become the query's) and
    `checkGrouped`.
  - At last the marks become slots after the aggregates: `#agg nAggs +
    i`. The evaluator reads a window value as it reads an aggregate, and
    `Env` is unchanged.
  - `winPlan` checks the function and its arguments, and makes the frame
    whole. The default is RANGE UNBOUNDED PRECEDING to CURRENT ROW, which
    without ORDER BY is the whole partition (every row a peer). It also
    refuses: DISTINCT and ORDER BY in a window aggregate (0A000, as
    PostgreSQL); RANGE offsets without exactly one ORDER BY column;
    GROUPS without ORDER BY; offsets with columns.
- **Running (execSel).**
  - The rows are kept first: a plain query takes the path that keeps its
    rows (`late`, with no early stop at LIMIT); a grouped one keeps the
    groups HAVING chose, with their aggregates (`WinRow`).
  - `winValues` then gives each row each call's value.
  - Then the select list, DISTINCT, ORDER BY and LIMIT run as before.
- **Per window (winValues and winPartition).**
  - Each row's partition key and ORDER BY values; the rows sorted by them,
    peers keeping their order. The sort is skipped when the rows already
    come in that order, and windows with the same partitioning and order
    share it.
  - Per partition: peer groups.
  - Ranking functions from the positions and groups.
  - lag and lead by position.
  - Frames by position (ROWS), by peer group (GROUPS) or by value (RANGE:
    a binary search for v - n and v + n, the direction and the NULLs'
    end taken into account; a NULL row's offset frame is its peers).
  - Aggregates through the query's own accumulators (`accumulate`,
    `finish`). A frame starting UNBOUNDED PRECEDING with no EXCLUDE only
    grows: one accumulator, its value made again only when its end moves.
    Other frames are summed afresh per row.

**Measured** on 1M rows (id, n = i % 97), through psql:

| Query | PostgreSQL 16 | lexdb |
|---|---|---|
| `row_number()` and `sum(id)` over `(PARTITION BY n ORDER BY id)` | 0.58 s | 2.4-2.7 s |
| `rank() OVER (ORDER BY n)` | 0.35 s | 1.82 s |
| `sum(n) OVER (ORDER BY id ROWS 10 PRECEDING)` | 0.34 s | 1.70 s |
| `lag(n) OVER (ORDER BY id)` | 0.30 s | 1.03 s |

The first lexdb version took 4.06, 1.99, 2.20 and 1.49 s.

In the executor with 300K rows, lag was 440 ms, against 176 ms for the
same subquery without it. A profile (the C build) spread the cost thin:
the sort's comparisons about 7%, the rest in allocation and copying.
Three changes brought it to 280-300 ms:
- skipping the sort when the rows are in order already;
- moving the kept rows instead of copying them;
- no partition key, and no slot copy, when there is none.

Sharing one sort between windows of one partitioning and order took the
first query from 3.77 s to about 2.5 s. What is left is the sort of 1M
rows by a closure, and the scan (9.45: about 0.6 µs a row): item 11's
work.

**Not done:**
- Inverse transitions: a sliding frame's aggregate is summed afresh per
  row, O(rows x frame).
- RANGE offsets over dates or intervals (lexdb has neither).
- Window calls in the ORDER BY of a UNION (0A000).
- Correlated subqueries in a window's arguments (an aggregate's
  `accumulate` evaluates without them).
- The window functions' float8 results (numeric here).

**Checked** by `exec_window` (33 lines: 28 queries' results as
PostgreSQL gives them, then errors and described types). Planted (39),
each caught:
- in ranking: rank as row_number; dense_rank as rank; cume_dist to the
  group's start; ntile's buckets even;
- in values: lag as lead; no default; last_value from the frame's start;
- in sorting: partitions not split; the partition left out of the sort;
  DESC ignored; NULLs' place ignored, in a window and in a SELECT's
  ORDER BY, and the window's default (DESC: first); no peers; the sorted
  check ignoring partitions; always taken as sorted; windows with other
  specs, or only another direction, sharing a sort;
- in frames: the default frame ROWS; a ROWS offset ignored; FOLLOWING one
  short; GROUPS by rows; RANGE's direction; RANGE's end not inclusive;
  EXCLUDE ignored; TIES excluding the row; the incremental value not made
  again; the `ROWS n PRECEDING` shorthand ending elsewhere;
- in planning: slots over the aggregates; a window's group aggregates not
  collected; an early stop at LIMIT; DISTINCT before the windows; WHERE
  allowed; bare `OVER w` refused; an ORDER BY override allowed; partition
  columns not read (9.31's narrowing); FILTER lost; percent_rank's type;
  window calls not scoped to their subquery.

Five survived the first run; the test then gained:
- a LIMIT with a whole-table window;
- WHERE's own message (the evaluator's has the same state);
- a bare `OVER w` with a frame;
- a window's DESC with its default NULLs;
- the `ROWS n PRECEDING` shorthand.

### 9.47 Batches, not rows: a prototype for aggregates

The user's idea (item 11 of 9.4), prototyped so that the two can be
compared: rows processed in batches of up to 1,024, not one at a time.

**Where it applies.** An aggregate query (with or without GROUP BY) over
one table read in primary key order: no join, no subquery, no index path,
no window calls, no DISTINCT or ORDER BY inside an aggregate. The parts
the batches evaluate:
- **Columns:** integers and booleans; columns of other types only for
  IS NULL, count and GROUP BY.
- **Expressions:** constants and parameters (each evaluated once), + - * /
  %, unary minus, the six comparisons, AND, OR, NOT, IS [NOT] NULL.
- **Aggregates:** count(*), count, sum, avg, min and max over integers,
  with FILTER.
- **Group keys:** one integer or boolean key, hashed as an integer; other
  keys as encoded strings.

Anything else, and any stored value of an unexpected kind (an integer
column holding another tag), returns before anything is done, and the row
path runs the query as before. `SET lexdb_batch = off` turns the batches
off; they are on by default. EXPLAIN ANALYZE shows them ("batches N").

**How** (`batchGroups` and the functions before it, at the end of
lexdb_exec.lxl).
- **Compiling.** The WHERE's conditions, the group keys and the
  aggregates' arguments and FILTERs are compiled into `BNode` trees.
- **Reading.** `fetchRaw` scans up to 1,024 stored rows. `bDecode` reads
  each row's tags once and writes the columns used into arrays (`BVec`:
  ints and NULL flags; values for other types). Large rows go through
  `rowOf`, as in the row path.
- **WHERE.** It is a list of the rows chosen, narrowed one condition at a
  time: one loop per node over the batch, not a tree walk per row. A
  comparison with a constant keeps the constant in a register. AND and OR
  evaluate their right side only on the rows the left leaves open, as
  `eval` does, so a division by zero in a row the left side excludes is
  not an error.
- **Groups.** Each chosen row's group is found or made, in the rows' order.
- **Aggregates.** `bAccum` adds each aggregate's values into plain
  integers per group, in one loop per aggregate. With no GROUP BY the
  running sum and count stay in registers.
- **The end.** The accumulators become the row path's `Groups` and `Acc`
  records, so `finish`, HAVING, the output and ORDER BY are unchanged.
  Sums overflow with 22003, as `arith` does.
- **Limits.** `tickN` counts a batch's rows for statement_timeout and
  turn-taking. Groups count toward max_statement_mem as in `addToGroup`.

**One difference.** A query whose rows hit two errors may report the other
one first, because each aggregate runs over a whole batch before the next.
In the row path every aggregate takes a row before the next row. Both
report an error. PostgreSQL does not promise which of several errors comes
first either.

**Checked.**
- **`exec_batch`:** 400 random aggregate queries, each run with batches
  off and on, must give the same results and errors.
  - **The table:** 1,800 rows (two batches and part of a third) with NULLs
    in every column; int, smallint and bigint, a boolean, texts; large
    rows of both kinds; a dropped column and an added one with a default.
  - **The queries:** arithmetic with division by zero and overflow, nested
    AND, OR and NOT, NULL constants, FILTER, and six kinds of GROUP BY.
  - **In a transaction:** 100 of them run inside a block whose own inserts,
    updates and deletes are not committed.
  - **Also:** overflowing sums, and the shapes left to the row path.
  - **The result:** all 400 the same. 338 ran in batches. 51 others were
    errors, which EXPLAIN ANALYZE cannot show. The rest read no rows or
    were max(id) read from the key's end.
- **The other tests.** Batches are on by default, so the suite exercises
  them too: about 1,400 queries in 27 test programs ran in batches, all
  with their expected results. exec_with's EXPLAIN ANALYZE line now shows
  "batches 5", for a LATERAL subquery's count, its outer value a
  parameter.

**Measured** in the executor, 1M rows of (id, g = i % 10, n = i % 97, v,
t), all in the cache. Best of five, in ms; the two rounds agreed within 4%:

| Query | Rows | Batches | Faster |
|---|---:|---:|---:|
| `count(*)` | 227 | 52 | 4.4× |
| 4 aggregates `WHERE n > 10` | 466 | 82–85 | 5.6× |
| `sum(v)` with three conditions | 450 | 93 | 4.8× |
| `GROUP BY g`, 3 aggregates | 479–491 | 124–129 | 3.8× |
| `GROUP BY n WHERE v % 2 = 0` | 465 | 99–102 | 4.6× |

**The hardware counters** per row (perf stat; 11 runs less 1, divided by
10):

| Per row | 4 aggregates, rows | batches | GROUP BY g, rows | batches |
|---|---:|---:|---:|---:|
| Instructions | 6,689 | 1,633 | 7,370 | 2,735 |
| Cycles | 2,191 | 404 | 2,221 | 593 |
| Instructions per cycle | 3.05 | 4.04 | 3.32 | 4.61 |
| Branch misses | 0.91 | 0.18 | 0.65 | 0.16 |
| Cache misses | 0.90 | 0.57 | 0.89 | 0.53 |

The user's reasons for batches were better branch prediction, prefetching
and use of the caches and registers.
- **Instructions.** Most of the gain is executing 3 to 4 times fewer:
  no tree walk, no tagged values and no allocation per row.
- **Instructions per cycle.** The rest: the CPU runs the tight loops
  better (3.0–3.3 rises to 4.0–4.6).
- **Branch misses.** Rare before (0.05–0.08% of branches; under one per
  row, about 15 of 2,200 cycles), so the predictor was not the limit.
- **Cache misses.** Below one per row either way, with the data in
  lexdb's cache. Prefetching would matter on rows read from the disk,
  which this did not measure.

**Against PostgreSQL 16**, the same table and queries through psql (the
results identical), best of five, in ms:

| Query | PostgreSQL, parallel | PostgreSQL, one core | lexdb rows | lexdb batches |
|---|---:|---:|---:|---:|
| `count(*)` | 15 | 26–27 | 233 | 54–56 |
| 4 aggregates `WHERE n > 10` | 26–27 | 59–60 | 468–470 | 88 |
| `sum(v)` with three conditions | 22 | 44–45 | 449–455 | 96–99 |
| `GROUP BY g`, 3 aggregates | 41–43 | 103 | 467–479 | 127–129 |
| `GROUP BY n WHERE v % 2 = 0` | 60–61 | 72–73 | 477–486 | 103–105 |

PostgreSQL runs these on two workers and its own process by default; on
one core (`max_parallel_workers_per_gather = 0`) it compares per core. The
row path was 7 to 18 times slower than PostgreSQL on one core; batches are
1.2 to 2.2 times slower.

**Where the batches' time goes now** (a native profile of the 4-aggregate
query):
- **Decoding: about 39%.** bDecode walks every row's tags.
- **The store's scan: about 37%.** It copies each entry out of its leaf
  (`scanIn`), then into the batch (`fetchRaw`), and loads the pages on the
  first run.
- **The evaluation itself: about 20%** (bEval, bAccum, and `checkedAdd`,
  which is a call, not inlined).

**What would come next:**
- **A scan that gives a leaf's entries in place,** not copied twice. Most
  of the store's 37%.
- **Decoding:** stop at the last column used; skip `partOf` for rows that
  cannot be large; decode nothing for `count(*)`.
- **More shapes:** filters and projections without aggregates (most of
  `SELECT ... WHERE`), joins' probe side, numeric columns (stored as text
  now, parsed per value), index paths.
- **The row format itself:** a page that keeps each column's values
  together would make decoding a copy. A storage format change, so the
  user's decision.
- **Parallel scans,** which PostgreSQL uses on these queries: the
  multi-core question.

### 9.48 The row format: options, and the fixed layout tried

The user asked (2026-11-10) for a better storage format, weighing inserts,
updates, ALTER and dropped columns, tried on the batches of 9.47.

**What the format costs now.** A row is its values in their places, each
a tag byte and its bytes:
- an integer takes 9 bytes;
- a numeric is stored as text and parsed on every read;
- a text is 5 bytes and its own.

Reading column k means walking columns 0 to k - 1. In the batches that
walk was the largest cost, at 39% (9.47).

**Three ways to go.**

- **A. A fixed layout per row,** as PostgreSQL's heap tuples but with
  every column's offset fixed:
  - a NULL bitmap;
  - each fixed-width column at a constant offset;
  - then the variable-length values' ends, and their bytes.

  A table keeps a list of layouts, and each row names its own. Reading a
  column is one load and a bit test, with no walk.
- **B. Column-grouped leaves (PAX).** A leaf page keeps its keys, then each
  column's NULL bitmap and values together. Decoding becomes nearly a
  copy, a scan reads only the bytes of the columns it uses, and a column
  of a page can be compressed.
- **C. A columnar cache.** The format stays. Decoded column arrays are kept
  per leaf version in memory, dropped when the leaf changes.

| | Tagged (now) | A: fixed layout | B: PAX leaves | C: column cache |
|---|---|---|---|---|
| Scan of a few columns | walks the columns before each | one load per column | a column's array, its bytes only | as B on a cached leaf, else as now |
| Point read | walks | direct | gathers from each column | as now |
| INSERT | encode, put | the same | shifts every column array of its leaf | as now, the leaf's cache dropped |
| UPDATE of a column | the row again | the row again (a fixed-width value could be patched in place) | one element; the leaf's version copied whole | as now, cache dropped |
| ADD COLUMN | no rewrite: older rows lack it (its default) | no rewrite: a new layout | no rewrite: a leaf without it gives the default | cache dropped |
| DROP COLUMN | no rewrite; every later row keeps a NULL in its place | no rewrite; a new layout without it, later rows smaller | no rewrite; a leaf converted when next written | cache dropped |
| Widening a type (int4 to int8) | no rewrite | a new layout: old rows keep the old width | per leaf | cache dropped |
| Other type changes | rewrite | rewrite | rewrite | rewrite |
| Space | a tag per value | a bit per value; a NULL fixed column keeps its bytes; int4 can take 4 | per-column compression possible | the cached copies in memory |
| The store | — | unchanged: values are still bytes | must know the schema; splits, merges, versions and conflicts by column | needs a leaf version to cache by |
| Risk | — | small: the encoder and decoders | large | moderate |

A changes only how a row's bytes are laid out. Everything else stays: the
B+tree, copy-on-write versions, per-row conflicts, large rows. B is the
better scan format, but it would rebuild the store. Section 0 keeps the
store free of the schema, and its write paths all work on whole entries.

**What was tried.** A, as an experiment beside the tagged form
(`LEXDB_ROWFMT=fixed`; the default stayed tagged). 9.50 replaced it with
the real layout; its rows (byte 7) are no longer read.
- **The row.** Byte 7 (no tag uses it), the place count, a kind byte per
  place, the NULL bitmap, the fixed part (8 bytes an integer, 1 a boolean,
  4 the end of a text's or numeric's bytes, 0 a dropped place), then the
  variable bytes.
- **What it stands in for.** The kind bytes stand for a layout number, so
  rows describe themselves without catalog changes. They cost as much
  space as today's tags; a layout number would take 2 bytes.
- **What stays tagged.** A row with a long text, or a value of another kind
  than its column's.
- **Readers.** Both layouts are read everywhere, so a table may hold both,
  as a migration would leave it.
- **Layouts.** Readers take a row's offsets from the table's current
  layout (made once per fetch of 256 rows, or per batch) when its kinds
  match; a catalog's layout number would do the same. A row of an older
  layout, from before an ALTER, makes its own.

**Checked.**
- **The suite in both layouts.** All 58 programs pass with every row
  written fixed (`LEXDB_ROWFMT=fixed`) and with the tagged default. That
  covers ALTER of every kind, COPY, the crash tests, the wire protocol
  and exec_batch's 400 random queries.
- **`exec_rowfmt`.** One table holds both layouts and three sets of places:
  rows written tagged, then fixed, old rows updated, a column added and
  one dropped between inserts. Another table gets the same statements,
  always tagged. 26 queries (aggregates, groups, filters, whole rows, long
  texts, numerics, DISTINCT) give the same results on both tables, with
  batches on and off.
- **Bugs found while building it.** Two showed up only in the batches:
  - the batch decoder took byte 7 for a tag;
  - an empty layout cache matched every row, which read the bitmap from
    byte 0.

**Writes, measured** (1M rows, in the executor; one run each):

| | Tagged | Fixed |
|---|---:|---:|
| INSERT ... SELECT 1M rows (5 columns) | 3,335 ms | 2,838 ms |
| INSERT ... SELECT 500K rows (20 columns) | 4,929 ms | 4,558 ms |
| UPDATE all 1M rows (an integer) | 2,449 ms | 2,343 ms |
| UPDATE 100K rows (a text longer) | 799 ms | 772 ms |
| Data file after the load | 59.6 MB | 63.2 MB |

Writes cost the same or a little less. The file is 6% larger only because
this experiment stores a kind byte per place. A 5-column row is 47 bytes
tagged and 50 here. With a 2-byte layout number it would be 46, and 30
with int4 kept in 4 bytes.

**Reads, measured.** Best of two rounds of five, in ms; "+b" is with
batches on:

| Query | tagged+b | fixed+b | tagged | fixed |
|---|---:|---:|---:|---:|
| `count(*)`, 5 columns | 52.8 | 40.6 | 226 | 206 |
| 4 aggregates `WHERE n > 10` | 86.2 | 75.5 | 475 | 449 |
| `sum(v)` with 3 conditions | 95.3 | 89.8 | 455 | 434 |
| `GROUP BY g`, 3 aggregates | 126.8 | 129.0 | 470 | 471 |
| `GROUP BY n WHERE v % 2 = 0` | 101.0 | 92.7 | 474 | 460 |
| 20 columns: `sum(c18) WHERE c17 > 50` | 96.2 | 63.4 | 347 | 347 |
| 20 columns: `GROUP BY c19`, 3 aggregates | 108.2 | 81.2 | 442 | 450 |
| 20 columns: `WHERE c1 = 3 AND c13 < 5` | 91.2 | 60.5 | 287 | 280 |
| 1,000 point lookups | 10.5 | 10.4 | 10.2 | 10.7 |

- **The 20-column table, with batches:** 1.3 to 1.5 times faster. Its
  columns used come late in the row, so the tagged walk was long.
- **The 5-column table:** 0 to 23% faster; its columns came early.
- **The row path and point lookups:** about the same. Their cost is
  elsewhere (making values, parsing and planning).

A check of a 2-byte layout number, taking only the place count in a
throwaway build, gave 2 to 10% more.

**Where the time goes now** (fixed layout, batches, native profile):

| Part | 4 aggregates | 20 columns, `sum(c18)` |
|---|---:|---:|
| The store's scan (`scanIn`, `fetchRaw`): copying each entry out of its leaf, then into the batch; `Store.load` 9 to 11% even when warm | 42% | 48% |
| Decoding (`bDecode`): now array writes with their bounds checks, and a batch's arrays made, more than reading the row | 33% | 39% |
| Evaluating and aggregating | about 20% | about 10% |

**What this says.**
- **A is worth having.** It is faster where the columns used come late,
  costs nothing on writes, and handles ADD and DROP COLUMN better than
  now: dropped columns stop costing space in new rows.
- **Making it real:**
  - a layout number per row, with each table's layouts in the catalog;
  - int2 and int4 at their width;
  - numerics in binary, not text parsed per read;
  - rewriting a table to the current layout when the user asks.
- **B's further gain is bounded by decoding's share,** a third of the batch
  time now, and costs the store's rewrite. Not now.
- **The next cost is the store's scan.** A scan that gives a leaf's entries
  in place, not copied twice, and a look at why `Store.load` runs on warm
  scans. Both help any format, and come before B or C would.
- **The batches decode every column for `count(*)`** (the planner's "all
  columns" for no column named). With no GROUP BY, only the columns of
  the conditions and aggregates are needed.

### 9.49 Scans: the columns read, and pages loaded

The steps after 9.48 that need no decision of the user's (approved
2026-11-10), each measured on 9.48's tables (1M rows of 5 columns, 500K
of 20).

**Page loads on warm scans: none.** A profile over 30 runs put 9% of the
time in `Store.load`. Timing each run shows that it is the first run's:
- **The first run:** 1,873 ms.
- **Every later run:** 73 to 81 ms, with no loads.

A cold scan is thus 25 times a warm one: about 15,000 pages at about 120
µs each, read one at a time though the file was in the OS's cache.
Section 3 says the drive wants many reads in flight. The scan should read
ahead.

**Only the columns used.**
- **Which columns.** With no GROUP BY, an aggregate query can use a column
  only inside an aggregate (42803). So the batches read the columns of
  the conditions and aggregates alone, none for `count(*)`, where the
  planner's set said "all". With such a set, large rows are read in part.
- **Tagged rows.** Read up to their last place used, not to their end.

| Query, batches | tagged before | after | fixed before | after |
|---|---:|---:|---:|---:|
| `count(*)`, 5 columns | 52.8 | 38.7–39.9 | 40.6 | 41.2–41.5 |
| 4 aggregates `WHERE n > 10` | 86.2 | 72.7–73.0 | 75.5 | 73.8–74.0 |
| `GROUP BY g` | 126.8 | 113.2–114.2 | 129.0 | 123.7–125.2 |
| 20 columns: `sum(c18) WHERE c17 > 50` | 96.2 | 94.7–99.9 | 63.4 | 63.3–64.1 |

On the 5-column table the tagged rows now read as fast as the fixed ones,
since their columns used come first. The fixed layout's gain stays where
the columns come late.

**Leaves read in place.**
- **The store call.** `Store.scanLeaves` gives a callback each leaf's own
  key and value arrays, and the range of them in the scan's range, inside
  the store's lock (snapshot or live tree). The scan used to copy each
  entry into a list in the store, then again into the batch.
- **The batches.** `fillBatch` decodes rows from the leaves straight into
  the batch's arrays (`bRowInto`, no store call). It stops when the batch
  is full, then resumes at the first row not taken, with a new descent per
  batch.
- **Read tracking.** Each leaf's whole range is noted as read, for
  serializable transactions. A batch that stops inside a leaf notes a
  little more than it read, which is safe.
- **What goes the old way:**
  - a range the transaction has written itself, since only `scan` merges
    its writes;
  - a key lookup;
  - a value stored apart, read by the row path. Its key is where the
    batch resumes.

| Query, batches | tagged before | after | fixed before | after |
|---|---:|---:|---:|---:|
| `count(*)`, 5 columns | 38.7–39.9 | 25.1–27.1 | 41.2–41.5 | 28.4–28.8 |
| 4 aggregates `WHERE n > 10` | 72.7–73.0 | 61.9–64.3 | 73.8–74.0 | 62.1–64.2 |
| `sum(v)` with 3 conditions | 85.3–87.7 | 72.7–75.3 | 90.2–91.3 | 75.9–77.0 |
| `GROUP BY g` | 113.2–114.2 | 104.3–105.8 | 123.7–125.2 | 113.1–116.6 |
| 20 columns: `sum(c18) WHERE c17 > 50` | 94.7–99.9 | 83.4–87.1 | 63.3–64.1 | 44.8–45.8 |
| 20 columns: `WHERE c1 = 3 AND c13 < 5` | 83.3–86.1 | 74.1–75.7 | 62.0–62.6 | 45.5–46.8 |

**Checked.**
- **The suite.** All 58 programs pass in both layouts.
- **Planted bugs.** Nine were planted in the scan and its use; each was
  caught:
  - the end of the range ignored;
  - the transaction's own writes not looked for;
  - a snapshot reading the live tree;
  - resuming after the row not taken;
  - a row stored apart skipped;
  - the conditions' columns not read;
  - tagged rows read one place short;
  - reads not noted (twice: see below).
- **The bug that survived.** Reads not noted survived exec_batch until it
  gained a write-skew check. A transaction counts rows in batches, another
  inserts into that range and commits, then the first writes and commits:
  40001, with batches as without.

### 9.50 The row layout, for real

The user said yes (2026-11-10) to making 9.48's layout real. They then
said no table rewrite is needed and no old file need stay readable, since
lexdb is not released. So there is no `VACUUM FULL`, and the experiment's
rows (byte 7) are no longer read.

**The row.**
- Byte 8, then the row's layout number (2 bytes), then the NULL bitmap.
- Then the fixed part, per place: an integer at its column's width (8, 4
  or 2 bytes), a boolean in 1, a text or numeric as the end of its bytes in
  2, and a dropped place in none.
- Then the variable part: texts, and numerics in binary
  (`Decimal.toBin`, added to the library for this: 2 to 22 bytes, read
  back with `Decimal.fromBin`, no text parsed per read).
- Two-byte ends suffice: a row in the layout has at most 255 places, each
  text under 256 bytes (LONG), and numerics of at most 22.

**The layouts.**
- **Kept in the catalog.** Each table's catalog row ends with its layouts,
  each a kind per place, the last the current one.
- **A new one per schema change.** `encTable` adds one when the table's
  kinds have changed: a column added, dropped or retyped.
- **No rewrite.**
  - A row keeps its layout number.
  - ADD COLUMN, DROP COLUMN and a widening retype (int4 to int8, say)
    rewrite no row: old rows are read through their own layout.
  - A retype that does rewrite (`retype`) puts its rows in the new layout
    first (`syncLayouts`).
- **Read through the table.** `decTable` makes each layout's offsets once
  (`Table.lays`). A row's decoding is then an index into them, in
  `decRowNeed` and in the batches' `bRowInto`. `fetch`'s fast path for
  the experiment's rows is gone: every row goes through `rowOf`.

**The tagged form stays for** a row with a long text (encLong), a row of
over 255 places, a value that does not fit its place's kind, and
`LEXDB_ROWFMT=tagged`, kept to compare the two and to test the tagged
reader. The fixed layout is now the default.

**Row sizes,** computed from the two formats:

| Table | tagged | 9.48's experiment | the layout |
|---|---:|---:|---:|
| big: 4 int4, a 6-byte text | 47 | 50 | 28 |
| wide: 12 int4, 8 texts of 43 bytes in all | 191 | 196 | 113 |

**Speed,** 1M rows (big) and 500K (wide), warm, in ms, two runs each:

| Query, batches | tagged | the layout | PostgreSQL, one core | PostgreSQL, parallel |
|---|---:|---:|---:|---:|
| `count(*)` | 27.9–28.7 | 22.8–27.1 | 30.1–31.4 | 15.0–17.8 |
| 4 aggregates `WHERE n > 10` | 65.5–67.4 | 55.2–60.9 | 60.3–67.9 | 25.4–25.7 |
| `sum(v)` with 3 conditions | 77.7–78.1 | 68.5–71.0 | 46.1–50.1 | 19.9–21.5 |
| `GROUP BY g` | 105.1–109.3 | 96.3–105.5 | 103.7–112.0 | 38.9–45.7 |
| `GROUP BY n WHERE v % 2 = 0` | 82.0–84.4 | 71.6–77.6 | 77.8–83.2 | 58.4–68.7 |
| wide: `sum(c18) WHERE c17 > 50` | 85.8–86.1 | 41.2–42.2 | 38.3–42.4 | 19.8–25.0 |
| wide: `GROUP BY c19` | 99.4–102.3 | 57.5–59.6 | 65.8–67.6 | 28.7–30.5 |
| wide: `c1 = 3 AND c13 < 5` | 71.9–72.8 | 41.1–41.6 | 30.4–31.6 | 16.9–20.3 |

- **The layout against tagged:** 3 to 12% faster on the narrow table, and
  twice as fast on the wide one.
- **Loads:** 12 to 23% faster: 2.8 s against 3.6 s for 1M rows, 4.4 s
  against 5.1 s for 500K wide ones.
- **Unchanged:** updates and 1,000 point lookups (10.5 to 11.1 ms).
- **Against PostgreSQL 16 on one core** (`max_parallel_workers_per_gather
  = 0`; the same data and results, timed through psql, best of five):
  - lexdb is ahead or level on five queries;
  - it is behind on `sum(v)` with three conditions (1.4 times) and on the
    wide table's two-condition count (1.3 times).

  PostgreSQL's default runs two workers. lexdb has one thread, so against
  that it is 1.2 to 2.7 times slower.

**Checked.**
- **The suite.** All 58 programs pass in both forms.
- **exec_rowfmt** now also covers:
  - a widening retype, whose old rows keep 4-byte integers;
  - a smallint added;
  - the integer types' limits and numerics' edges;
  - a rewriting retype, int to numeric.

  It shows each table's rows by layout: five layouts and the tagged form,
  then one layout after the rewrite. Its 33 queries give the same results
  as an all-tagged copy, batches on and off.
- **Planted bugs.** Eleven were planted, and ten were caught: widths,
  offsets, layouts not stored or not placed, the layout number ignored,
  missing values, numerics as text, and retype not syncing.
- **The one that survived** is `encFixed`'s check that the table's last
  layout is its current one. No path now writes rows between a schema
  change and its layout's being made, so it is kept as a guard for
  future code.

### 9.51 Read-ahead

The user asked for read-ahead (2026-11-10) after 9.49 found cold scans
25 times slower than warm ones.

**Why cold scans were slow.** The data file is opened with O_DIRECT (since 9.125: buffered), so
every page read is a disk read: the operating system caches none of it. A
scan read one 4 KiB page at a time. A probe in C, on this machine's disk:

| O_DIRECT reads | per page |
|---|---:|
| random 4 KiB | 131 µs |
| sequential 4 KiB | 65 µs |
| 4 threads, 4 KiB each | 37 µs |
| sequential 64 KiB | 7.6 µs |
| sequential 256 KiB | 4.2 µs |

Larger reads cost far less per page than parallel small ones. The pages
a cold `count(*)` read were 98% each one after the last: checkpoints
write a tree's leaves in key order, with the internal nodes between runs
of about 60.

**The read-ahead.**
- **Which reads.** A forward scan (`scanIn`, and `scanLeaves` for the
  batches), on the live tree or a snapshot, that needs a leaf not in
  memory.
- **What it reads.** That leaf, and the leaves after it under the same
  parent that are not in memory and are on the pages right after it
  (`runAt`). They are read in one `pread` (`File.readPages`) and
  installed together (`loadAhead`).
- **How much.** A run starts at 8 pages and doubles with each read, up to
  64 (256 KiB). It is capped at a 32nd of the cache's budget, so a small
  cache does not evict a run before the scan reaches it.
- **Scans in parts.** The transaction keeps the run's size for its tree,
  so a scan its caller takes in parts (a batch at a time) keeps its long
  runs.
- **Not lookups.** A lookup reads its one page, as before.
- **Counted.** The store's stats count reads ahead and their pages.

**Cold runs,** the first query after opening the store, 1M and 500K rows
in the layout:

| Query | before | runs restarting per call | runs kept |
|---|---:|---:|---:|
| `count(*)`, batches | 886 ms | 213 ms | 127 ms |
| `count(*)`, row path | 1,171 ms | 455 ms | 351 ms |
| 20 columns: `sum(c18) WHERE c17 > 50`, batches | 1,354 ms | 236 ms | 177 ms |
| `sum(length(t)) WHERE id < 100000` | 172 ms | 97 ms | 88–97 ms |

Warm runs are unchanged. A cold batch scan is still 4 to 5 times its warm
time. Disk time is now about 4 µs a page, so most of what is left is
decoding pages and the scan itself, done one after the other. Reading
the next run while the last is decoded would overlap them. It needs a
task per scan, not done yet.

**Checked.**
- **store_ahead,** new: a tree of 8,000 keys, a few hundred rewritten
  after a checkpoint so their leaves move. Read from a cold cache, on the
  simulated disk and a real directory:
  - a scan, the leaves in place, a snapshot's scan, and a scan with the
    transaction's own writes give the model's entries in order, with most
    pages read ahead;
  - a scan in parts keeps runs over 16 pages on average;
  - lookups read none ahead.
- **Planted bugs.** Five were planted, and four were caught:
  - pages not checked to follow one another;
  - every page copied from the run's start (caught only on the real
    directory, which is why the test runs there too);
  - the run's size not kept between scans;
  - a snapshot's run taken from the wrong child.

  The survivor installs a run without its first page. The scan then
  reads that page again alone: one extra read, no wrong result.

### 9.52 Batches beyond aggregates: scans, top-N, texts

The user asked (2026-11-10) to extend the batches. Ten query shapes the
row path still ran, timed through psql against lexdb and PostgreSQL 16
(the same 1M-row table, warm, best of five), showed where it was
furthest behind:
- a filtered scan giving rows: 10 times behind;
- `ORDER BY ... LIMIT`: 35 times, the whole result sorted;
- `LIKE`: 13 times;
- an aggregate over a join: 8 times.

**The first table scanned in batches (`batchLevel`).**
- **What runs it.** A query's first level, when it is a forward scan of
  its table's key (not an index, nor key lookups only, nor correlated)
  and has a condition the batches evaluate. This covers queries giving
  rows, joins from their first table, and aggregates `batchGroups` does
  not take.
- **How.** Rows are decoded a batch at a time (`fillBatch`, in place);
  the level's conditions pick the rows over the batch. Only the rows kept
  become rows and go on through `tryRow`, as the row path's, which checks
  every condition again.
- **Any condition, in any order.** Every condition is pure and `tryRow`
  checks them all, so the batches may use any of them in any order.
- **Errors.** A batch on one of whose rows a condition gives an error is
  read by the row path from the batch's start. The row path tries the
  conditions in order and gives the error only if it reaches that row: a
  LIMIT may stop it first. A value a batch cannot hold falls back the
  same way.
- **Counting.** The rows a batch drops count as read, so EXPLAIN ANALYZE
  gives the row path's counts, with "batches N". A LIMIT stops the scan
  in the batch it ends in.

**Top-N.** `ORDER BY` with `LIMIT` keeps only the first `LIMIT + OFFSET`
rows.
- **Cutting.** The rows kept are sorted and cut when they reach twice
  that (`keepFirst`). The sort is stable and earlier rows stay first, so
  ties come out as the full sort gives them.
- **The bar.** A row that sorts at or after the last kept row is dropped
  on one comparison.
- **Memory.** `max_statement_mem` now counts only the rows kept, so
  `exec_limits`' LIMIT 5 sort is no longer stopped. One with LIMIT 15000
  is.

**Texts in batches.**
- **Comparisons.** A column of other values (texts, numerics) compared
  with a constant, on either side, is `ValCmp`. It runs eval's own
  `compare` per row, the constant made once.
- **LIKE.** `LIKE`, `NOT LIKE` and `ILIKE` with a constant pattern are
  `Like`.
- **A faster LIKE everywhere.** `likeMatch` turned the text and the
  pattern into code points on every call. A pattern of literal text and %
  only (no _, no escape character, not ILIKE) is now matched as bytes:
  its pieces at the start, at the end and in order between (`likePieces`).
  UTF-8 text matches a literal piece only at a character's start, so this
  gives what code points did. The row path uses it too.

**Results,** ms, through psql:

| Query | before | now | PostgreSQL, one core | parallel |
|---|---:|---:|---:|---:|
| `select id, v from big where n = 5` | 346 | 86–104 | 36 | 17 |
| `... where v > 90000` (100K rows out) | 399 | 173–200 | 51 | 49 |
| `where n < 50 order by v desc limit 10` | 2,017 | 261–274 | 57 | 25 |
| join, `where b.n = 7` | 361 | 94–102 | 34 | 17 |
| `count(*) where t like 'row1%'` | 580 | 79 | 43 | 20 |
| aggregate over a join, no condition | 1,209 | 1,200 | 149 | 56 |
| `count(distinct n), count(distinct g)` | 444 | 448 | 209 | 211 |
| `min(t), max(t)` | 382 | 384 | 71 | 29 |

The last three still take the row path:
- **The join's aggregate** joins by a key lookup per row: a million
  lookups into a 10-row table. PostgreSQL hashes the small side. That is
  the planner's choice, left for now (section 0).
- **DISTINCT aggregates, and min or max of a text,** are not batch
  aggregates yet.

**Checked.**
- **The suite.** 61 programs pass in both row forms.
- **exec_batch** gained:
  - 200 random queries giving rows, in six shapes: plain, LIMIT and
    OFFSET, inner and left joins, an aggregate over a join, DISTINCT.
    Some ran committed, some in a transaction with its own writes;
    batches on and off give the same.
  - Text conditions in its generator, on the aggregate path too.
  - A LIMIT reached before a row whose condition fails: rows, not the
    error.
  - EXPLAIN ANALYZE of a LIMIT, stopping in its first batch.
- **exec_topn,** new: 300 random `ORDER BY ... LIMIT ... OFFSET` queries,
  with ties, NULLs, `NULLS FIRST` and `LAST`, expressions, output columns
  by number, a join, and batches on and off. Each gives exactly the full
  sort's rows from OFFSET on, with and without a key to break ties.
- **exec_like,** new: 128 LIKE, NOT LIKE, ILIKE, ESCAPE and text-comparison
  queries over multi-byte, empty and NULL texts, both through the rows
  and through the aggregates. The expected lines are PostgreSQL 16's own
  output.
- **EXPLAIN ANALYZE.** `exec_join` and `exec_with` now show "batches 1"
  on scans that batch; their counts are unchanged.
- **Planted bugs.** 17 were planted, and 15 were caught.
  - **The scan:** rows dropped not counted; an error not left to the
    row path; the cursor not put back; emit's stop ignored (caught once
    the LIMIT check was added).
  - **Top-N:** the offset's rows; the comparison's direction; the bar
    from the wrong row; a cut one short.
  - **LIKE and comparisons:**
    - a middle piece found over the last;
    - the end not checked;
    - the escape character not looked for;
    - `_` taken as literal;
    - a constant on the left;
    - ILIKE as LIKE;
    - NULL texts.
  - **Not caught, and why:**
    - Another table's column taken as a batch column: the planner never
      puts one in the first level's conditions, so that check is a guard.
    - Trying the conditions after one that does not compile: harmless,
      as shown above, so the code now does it on purpose.
  - **Not planted:** keeping rows tied with the bar (`> 0` for `>= 0`)
    would only cost time, since the next cut drops them.

**Aggregates of values.**
- **What batches.** `batchGroups` takes `min` and `max` of a column of
  other values (texts, numerics) and `sum` and `avg` of a numeric one.
- **How.** Each group keeps a value, updated row by row in the scan's
  order with eval's own `arith` and `compare` (`bAccVal`), as `accumulate`
  does.
- **Ties.** Checking that showed the row path keeping the first of equal
  values. PostgreSQL keeps the last: for a plain numeric holding 1.0,
  1.00, 0.50, 0.5 and 0.500, its `min` and `max` are 0.500 and 1.00.
  Both paths now keep the last.
- **Time.** `min(t), max(t)` on 1M rows: 384 to 88 ms (PostgreSQL on one
  core: 71).
- **exec_batch** gained:
  - in its generator: `min` and `max` of texts, and the four aggregates of
    a numeric added after the rows, so its default is their missing value;
  - that tie case, with PostgreSQL's answers.
- **Planted bugs.** Of seven, five were caught:
  - max taken as min;
  - NULLs counted;
  - the count not given;
  - the first of equal values kept, in the batches;
  - the first of equal values kept, in the row path.

  The two not caught give the same results:
  - keeping the first of equal values in a column whose equal values are
    identical (a typed numeric, a text), before the tie case was added;
  - `sum` of a text in batches, which gives the row path's error through
    the same `arith`.

### 9.53 Decoding: the byte readers, and a column at a time

The user said (2026-11-10) that lexdb was still slower across the
benchmarks. A native profile of `sum(v)` with three conditions showed
decoding at about 70% of the time:
- `binary.readI32LEStr` alone: 28%;
- `bRowInto`: 28%;
- `layOf`: 8%.

**The byte readers.** `lib/binary` read an integer with a loop over its
bytes. The native code for that loop does all of this for each byte:
- takes and drops a reference to the string;
- copies the string's pointer and length;
- checks the index's addition for overflow, and the bounds;
- multiplies for the shift, and checks the shift's range.

That is about 35 instructions a byte. A micro-benchmark over the same
4 KiB, per value read:

| Read | ns |
|---|---:|
| `s[i]` in a plain loop (borrowed string) | 0.32 a byte |
| `readI32LEStr`, the loop | 7.5 |
| `readI32LEStr`, unrolled into statements | 2.8 |
| `readI32LEStr`, one expression | 2.7 |
| the expression written in place | 1.0 |

- **The change.** The library's 24 byte loops (readers and writers,
  strings and arrays) are unrolled, and its readers are single
  expressions. Same bytes, same results; the language suites pass.
- **What is left.** The rest of the 2.7 ns is the call, which the native
  compiler does not inline, and a reference to the string taken and
  dropped per call. Removing it is a compiler change (inlining small
  functions, no reference count on a borrowed string's index), the
  user's to decide.

**A column at a time (`bRunInto`).**
- **The run.** In a leaf, consecutive rows nearly always share a layout.
  `fillBatch` now takes the rows from one in the fixed layout up to the
  first in another layout (or not fixed, or the batch full).
- **The loops.** Per column used, the run has one offset, one kind and
  one NULL bit, so each column is a tight loop over the run's rows. An
  integer is read with the expression in place (8, 4 or 2 bytes), into
  the batch's array taken out of its record for the loop.
- **The rest.** Other rows (tagged, stored apart, another layout) go
  through `bRowInto` as before.

**Results,** in process, warm, ms (PostgreSQL 16 through psql, best of
five):

| Query | 9.52 | readers | + columns | PG one core | PG parallel |
|---|---:|---:|---:|---:|---:|
| `count(*)` | 23–27 | 22 | 14 | 30–31 | 15 |
| 4 aggregates `WHERE n > 10` | 55–61 | 49–51 | 33 | 60–68 | 25 |
| `sum(v)` with 3 conditions | 68–71 | 57–59 | 33 | 46–50 | 20 |
| `GROUP BY g` | 96–106 | 83–86 | 54 | 104–112 | 39–46 |
| `GROUP BY n WHERE v % 2 = 0` | 72–78 | 62–65 | 37–38 | 78–83 | 58–69 |
| wide: `sum(c18) WHERE c17 > 50` | 41–42 | 37–38 | 22–23 | 38–42 | 20–25 |
| wide: `GROUP BY c19` | 58–60 | 51 | 32 | 66–68 | 29–31 |
| wide: `c1 = 3 AND c13 < 5` | 41 | 33–34 | 21 | 30–32 | 17–20 |
| row path: `count(*)` of a subquery | 389 | 219 | 219 | | |

- **Against one core:** lexdb is ahead on all eight aggregate queries, by
  1.4 to 2 times.
- **Against PostgreSQL's two workers:** lexdb is ahead or level on four,
  and behind by 1.3 to 1.7 times on the other four.

**Checked.**
- **The suites.** 61 lexdb programs pass in both row forms; the 413
  native and 797 run tests of the language pass with the new library.
- **Planted bugs.** Seven were planted in the run decoder, and six were
  caught:
  - a run not ended at another layout;
  - int4 or int2 not sign-extended;
  - the NULL bit of the next place;
  - missing values not given;
  - a run longer than asked.

  The survivor reads a dropped place. That cannot happen: a used column's
  place is never a dropped one in any layout, since places are not
  reused.

**Point lookups,** after the batches. A profile of 500,000 lookups by key
in one process (10 to 11 us each) put:
- 30% in parsing;
- 25% in planning;
- 19% in the read.

Two changes:
- **A snapshot's get.** A statement's read was a one-key scan: a scan's
  setup for one entry. `snapGet` descends to the key's leaf in the
  snapshot once.
- **Reserved words.** `isReserved` looped over 56 words for each name the
  parser read. A `match` on the words is three times faster (89 to 28 ns
  a word). `isKw` reads the token in place, not a copy.

Together they take a lookup from 11.4 to 10.1 us in one process. Parsing
and planning are still about half: a statement cache keyed by its text,
or the extended protocol's prepared statements, skip both.

### 9.54 Unix sockets; the cache sized from memory

The user asked (2026-11-10) for Unix sockets.

**Addresses.** `lexdb DATADIR [ADDR ...]` listens on every ADDR:
- `HOST:PORT` over TCP; with none given, 127.0.0.1:5433 as before.
- A directory: a socket in it named as PostgreSQL names one,
  `.s.PGSQL.PORT`, with the first TCP address's port (its real one when
  given as 0; 5433 without one). `psql -h DIR -p PORT` and libpq's
  `host=DIR` find it.
- Any other path with a `/`: the socket file itself.

Each listener has its own accept loop (`lexdb_wire.acceptAll`), so
connections come in through any of them. A connection is the same over
either: the wire code's one TCP call, `setNoDelay`, fails harmlessly on a
socket.

**The socket file.**
- **Left by a server that is gone** (a SIGKILL): a connect to it is
  refused, and it is removed and made again.
- **A server still answers on it:** an error, not replaced.
- **Not a socket:** an error; it is never removed.
- **On stop** (SIGTERM, SIGINT): the files made are removed.

**The cache.** Measuring pgbench through the sockets showed lexdb's
latency unchanged (233 us) where PostgreSQL's halved. The cause was not
the socket: a Lexell echo server over a Unix socket answers in 55 us, as
a C one does. It was the cache. The server's 128 MB default holds about
two thirds of pgbench's 1M-row table. lexdb reads its data file past the
kernel's cache (O_DIRECT; since 9.125 buffered), so every miss went to the disk: 189,086 pages
read and 169,455 evicted in that run. PostgreSQL's 128 MB of shared
buffers is backed by the kernel's cache, which on this machine is most of
its 23 GB. The server now takes a quarter of `/proc/meminfo`'s MemTotal
(128 MB at least; `LEXDB_CACHE_MB` still decides when set).

**Results,** pgbench's select (`SELECT abalance FROM acct WHERE aid = :aid`,
1M rows), both through Unix sockets, cache warm, transactions/s:

| Mode, clients | lexdb, 128 MB | lexdb, cache warm | PostgreSQL 16 |
|---|---:|---:|---:|
| simple, 1 | 4,283 | 11,371 | 9,867 |
| prepared, 1 | 7,052 | 13,250 | 12,401 |
| simple, 8 | 19,881 | 22,398 | 64,038 |
| prepared, 8 | 24,824 | 29,614 | 79,836 |
| simple, 32 | 20,283 | 22,558 | 203,881 |
| prepared, 32 | 26,615 | 34,230 | 287,495 |

- **One client:** lexdb is ahead, by 15% simple and 7% prepared.
- **Eight and more clients:** PostgreSQL runs a process per connection on
  the 16 cores. lexdb runs its statements on one thread, which tops out
  at 22,000 to 34,000 statements/s. Running statements on several cores is
  a runtime change, the user's to decide.

**Checked.**
- **`wire_unix`.** Server and client (lib/postgres) in one process:
  - a TCP address and a directory;
  - rows written through the socket, read through TCP;
  - a second server on a served socket refused;
  - a stale socket replaced;
  - a plain file left alone;
  - a socket at a path of its own.
- **Planted bugs.** Six were planted, and all six were caught:
  - a live socket replaced;
  - a plain file replaced;
  - the directory's socket on 5433 whatever the port;
  - a stale socket kept;
  - one listener served;
  - a socket file not recorded for removal.
- **By hand.** The real server was tried with psql through the socket,
  SIGKILL then a restart over the stale file, a second server, a plain
  file, and SIGTERM (which removes the file).
- **The suites.** 62 programs pass in both row forms; the crash test
  passes 4 rounds.

### 9.55 io_uring again: not for sockets, not yet for files

*Corrected by 9.56: the socket result below measured a test client's
spurious wakeups under WSL2, not io_uring.*

The user asked (2026-11-10) whether now is the time to switch to
io_uring, since 9.17 measured it using less CPU.

**Where the SQL thread's time goes now.** pgbench's select with the cache
warm (no disk reads), CPU per select from `/proc`:

| Through, mode, clients | selects/s | user | system |
|---|---:|---:|---:|
| Unix socket, prepared, 32 | 35,135 | 13.0 us | 15.1 us |
| Unix socket, simple, 32 | 23,195 | 27.3 us | 16.1 us |
| TCP, prepared, 32 | 44,360 | 11.7 us | 10.7 us |
| TCP, simple, 32 | 33,491 | 18.5 us | 11.0 us |

System time is now about half of a prepared select (a third in 9.17),
because user time fell. The runtime registers a socket with epoll once,
edge-triggered, so a select costs three system calls (the read, the read
that finds nothing more, the write) and a share of an `epoll_wait`.

**Sockets measured** (`sockbench.c` in the scratchpad: a C server on one
thread answering 60-byte requests with 80 bytes, clients on other cores,
over a Unix socket; kernel time per message):

| Server | 1 client | 8 clients | 32 clients | messages/s at 32 |
|---|---:|---:|---:|---:|
| epoll, edge-triggered (as the runtime) | 25.4 us | 18.3 us | 18.1 us | 53,900 |
| io_uring, a receive then a send per message | 27.2 us | 30.6 us | 30.4 us | 32,500 |
| the same, with SINGLE_ISSUER, DEFER_TASKRUN or COOP_TASKRUN | | 30.3 us | 30.2 us | 32,700 |
| io_uring, a receive per message, send by `write` | | 30.2 us | 29.9 us | 32,600 |
| io_uring, multishot receive into provided buffers | 26.0 us | 29.9 us | 29.4 us | 33,600 |
| the same, send by `write` | 25.2 us | 26.3 us | 27.0 us | 36,200 |

- **On this kernel** (6.18, WSL2), io_uring's socket receive costs about
  10 us more per message than epoll, in every form tried: re-armed or
  multishot, with or without the setup flags.
- **The floor.** Even epoll in C spends 18 us of kernel time per message;
  lexdb's 10.7 to 16 us is at that floor already. Most of it is the
  socket's own work (copying, waking the client), which no interface
  removes.

**Files.** 9.17 still holds: io_uring would save at most 17 us of the SQL
thread's time per cache miss. Since 9.54 the server's cache is a quarter
of memory, so the measured workloads miss only when cold. A cold scan
reads a run of up to 64 pages in one `pread` (9.51), so its per-read cost
is shared.

**So: not now.**
- **Sockets:** io_uring would cost more here, not less.
- **Files:** it would matter only for data well beyond the cache, which
  none of the benchmarks are.

Two things would change this:
- **Bare metal** (section 8's open question). WSL2's virtual machine may
  make io_uring's receive dearer than a host kernel does; it should be
  measured there before being ruled out.
- **Working sets past the cache.** Then the file half of 9.17 applies
  again.

**What would pay instead.** One SQL thread tops out at 35,000 to 44,000
selects/s even if the kernel cost nothing: 13 us of user time a select
alone gives 77,000. Statements on several cores (a runtime change, the
user's decision) would also spread the sockets' kernel time over the
cores. That is what PostgreSQL does, with a process per connection, to
reach 287,000.

### 9.56 io_uring for sockets, measured properly: it wins

The user had read Jasny et al., "io_uring for High-Performance DBMSs: When
and How to Use It" (VLDB 2026, arXiv 2512.04859), doubted 9.55, and asked
whether the disk or the drive count was to blame. Neither: the socket test
touches no disk. `bench/sock/sockbench.c` (rewritten from 9.55's, now in the
tree) has one C server thread answering 60-byte requests with 80 bytes,
the server's CPU per message (its thread plus any SQPOLL thread) and IPIs
per message from `/proc/interrupts`.

**Batching was not the problem.** Every `io_uring_enter` carried a turn's
sends and re-armed receives for all connections (64 SQEs at 32 clients)
and waited in the same call. Neither POLL_FIRST, nor waiting for 4 or 8
completions, nor dropping the wait's timeout, changed the 31 us a message.
SQPOLL moved the work to its kernel thread and cost more in total (40 us).

**Wakeups are.** With clients that poll instead of sleeping, so no task is
ever woken on another CPU (8 clients, no work):

| | epoll | io_uring |
|---|---:|---:|
| clients sleep in `read()` | 18.7 us, 1.0 IPI | 30.6 us, 2.0 IPIs |
| clients spin | 2.8 us | 1.9 us (358,700 / 489,500 msgs/s) |

Every IPI costs the sender about 15 us under WSL2 (Hyper-V); on bare
metal about a microsecond. Pinning tasks to CPUs changed nothing, and a
server that polls 50 us before sleeping did not remove the second IPI.

**Where the second IPI comes from** (tracefs `ipi_send_cpu` with stack
traces; root was needed once). Both IPIs are sent by the server and both
wake the client:

- `sock_def_readable < unix_stream_sendmsg`: the reply. Expected.
- `unix_write_space < sock_wfree < unix_wfree`: the server's *read* of the
  request frees its skb, which returns send-buffer space to the client's
  socket, and Unix sockets then wake every sleeper on that socket,
  including a client blocked in `read()` (`autoremove_wake_function` does
  not look at the event mask). The client wakes for nothing and sleeps
  again. epoll without work replied before it slept again, so it showed one
  IPI; io_uring holds the reply until the turn's batch is submitted, and
  any real work does the same for epoll, so both then pay two.

A client waiting in `poll(POLLIN)`, as libpq and pgbench do, filters the
write-space wakeup out (`pollwake` checks the mask); TCP wakes for write
space only when a writer was blocked for it. 9.55's client was the worst
case and not a realistic one.

**Realistic clients** (32 clients, 13 us of work a message, about lexdb's
SQL time for a prepared point select):

| Through, client waits in | epoll | io_uring | io_uring saves |
|---|---|---|---:|
| Unix, `read()` (9.55's test) | 21,600/s, 44.6 us | 22,700/s, 43.6 us | 2% |
| Unix, `poll()` (as libpq) | 30,700/s, 31.7 us | 33,700/s, 29.4 us | 7% |
| TCP | 41,200/s, 23.6 us | 45,100/s, 19.9 us | 16% |

Over TCP the overhead beyond the 13 us of work falls from 10.6 to 6.9 us,
a third, with 23 SQEs per call. TCP costs the server less than Unix sockets
here, as lexdb's own numbers in 9.55 showed (10.7 against 15.1 us of
system time).

**Polling before sleeping.** One client at a time (`poll()` client, 13 us
of work): a server that polls up to 50 us before blocking goes from 13,500
to 20,800 round trips a second (74 to 48 us each), one IPI fewer, for 5 us
more CPU a message (the polling). Under load it changes nothing, since the
server never gets as far as sleeping.

**What applies from the paper here:** batched submission and the
completion model, DEFER_TASKRUN with a single issuer, and (for later, with
larger messages) registered buffers. Not here: IOPOLL and NVMe passthrough
(WSL2's disks are virtual, `io_poll` 0); SQPOLL (costs more in total);
`fsync` through io_uring (a worker thread, as 9.17 found: 78 us against 33).
More drives would matter only past one drive's IOPS, which lexdb's one SQL
thread is far from.

**So 9.55's "not for sockets" is withdrawn.** io_uring with a turn's
operations batched into the waiting call saves 7 to 16% of the server's
CPU a select here, and should save more where wakeups are cheap. The user
said to go ahead (2026-11-10) with: an io_uring event loop in the Lexell
runtime, beside epoll behind a switch, measured with pgbench against lexdb
over TCP and Unix sockets; then polling before sleeping.

### 9.57 io_uring in the runtime, behind a switch; polling before sleeping

Built as 9.56 proposed (the user: "go ahead", 2026-11-10), in the native
runtime (`compiler/native/rt.c`); the C backend's runtime keeps epoll.

**`LXL_URING=1`.** `net`'s `Conn.read` and `ReadHalf.read` now call one
runtime function, `lxllib_net_recv`, that parks until data (before, the
library looped over a non-blocking read and a readiness wait). Through the
ring it queues an `IORING_OP_RECV` into the caller's buffer and parks; the
loop's wait is one `io_uring_enter` that submits every queued receive and
waits for the first completion (SINGLE_ISSUER | DEFER_TASKRUN, so
completions are made only inside that call, on this thread). A turn of the
scheduler costs one system call for all its reads, where epoll costs a read
that finds nothing per socket plus an `epoll_wait`. Writes stay `send`.

- **Everything else stays with epoll.** The epoll set is watched from the
  ring by a multishot poll on its descriptor. A ring socket is in the set
  for hangups only (EPOLLRDHUP): with EPOLLIN or EPOLLOUT in it, every
  message, and every write-space wakeup (9.56), would also fire the set.
  A readiness wait (a write that found the buffer full, a timed wait) adds
  the bit for its duration with EPOLL_CTL_MOD, which reports readiness
  already there.
- **Stopping a read.** A read whose task is cancelled, or whose deadline
  passes, queues an `IORING_OP_ASYNC_CANCEL` and submits and reaps it at
  once: a receive waiting for data is cancelled inline, so the task goes
  on in the same turn as with epoll (`net_accept_cancel` checks the order).
  Data that arrived meanwhile is returned rather than lost; the buffer is
  never written after the call returns.
- **One ring per process**, made at the first socket; a `task.workers`
  child closes the parent's and makes its own.
- **Tests:** the library's 306, lexdb's 62 and the 797 of the conformance
  suite pass with epoll; the library's and lexdb's pass with `LXL_URING=1`
  too, and the library's with `LXL_URING=1 LXL_SPIN_US=50`.

**pgbench point selects** (`bench/sock/pgsel.sh`: 1M rows, prepared,
cache warm, 10 s runs, the server's CPU per select from `/proc`; averages
of two rounds, the server restarted per mode):

| Through, clients | epoll | io_uring | |
|---|---|---|---:|
| Unix, 32 | 34,160/s, 28.3 us | 38,950/s, 24.9 us | +14% |
| Unix, 8 | 28,880/s, 33.3 us | 30,620/s, 31.4 us | +6% |
| Unix, 1 | 13,350/s, 45.3 us | 12,780/s, 43.2 us | -4% |
| TCP, 32 | 42,560/s, 22.8 us | 45,720/s, 21.2 us | +7% |
| TCP, 8 | 29,910/s, 21.5 us | 29,430/s, 21.6 us | 0 |
| TCP, 1 | 5,050/s, 33.1 us | 4,660/s, 34.8 us | -8% |

Under load io_uring saves 7 to 12% of the server's CPU a select and gains
up to 14% throughput, as `sockbench` predicted (9.56). With one client
there is nothing to batch, and it is a little slower. Runs vary: a second
series gave io_uring at Unix/32 34,560 once against about 38,700 three
times.

One client over TCP manages only 5,000 round trips a second in both modes:
200 us each, against 75 us over a Unix socket. A C ping-pong over loopback
TCP shows the same (4,300 to 4,500/s), so it is WSL2's loopback TCP, not
lexdb.

**`LXL_SPIN_US=N`: polling before sleeping.** When the loop would sleep
with tasks waiting for sockets, it looks without waiting for up to N us
first (never past the nearest timer). 50 us, averages of two rounds:

| Through, clients | without | with 50 us |
|---|---|---|
| Unix, 1 | 13,340/s, 45 us | 19,370/s (+45%), 49 us |
| TCP, 1 | 4,500/s, 34 us | 3,400/s (-25%), 82 us |
| TCP, 8 | 29,300/s, 22 us | 31,100/s (+6%), 27 us |
| 32 clients | | no change |

It pays only when the next request comes within the window. Over a Unix
socket pgbench's next request is back in about 50 us, so the loop is still
awake for it; over WSL2's loopback TCP a round trip is 200 us, so the loop
spins 50 us for nothing and sleeps anyway, which costs CPU and, here,
throughput. A fixed spin is therefore not a default. The shape that would
be: adaptive, as KVM's halt polling (spin only while recent waits were
shorter than the window; grow the window when spinning succeeds, drop it
when the wait after spinning was long).

**Not done:**
- Writes through the ring. They usually complete at once, so the saving
  is one system call per batch at most; it needs buffers kept alive until
  completion, and ordering for partial sends.
- The C backend's runtime (`rt.h`): epoll only.
- io_uring as the default: it needs measurements where wakeups are cheap
  (bare metal), and the one-client case is 4 to 8% slower here.
- Adaptive spinning (above).
- Files through the ring (9.17).

### 9.58 Files through the ring; one server per data directory

Step 1 of the plan the user agreed (2026-11-10): io_uring in the runtime
for sockets and files where the kernel has it; files first.

**`fs.pread`, `pwrite`, `fdatasync`, `fsync`, `fallocate`** (new in
`lib/fs`): positioned I/O on a descriptor with C buffers (O_DIRECT's
aligned ones), a count or 0, or -errno. Each asks the runtime first
(`lxllib_file_op`): with a ring (`LXL_URING=1`, native backend) it queues
IORING_OP_READ, WRITE, FSYNC (DATASYNC for fdatasync) or FALLOCATE and
parks, not cancellably, until the completion; without one, or when no
other task could run (as `rt_blocking` decides), the call is the blocking
C call it was. `fallocate` falls back to `posix_fallocate` on EOPNOTSUPP.
lexdb's disk layer uses these instead of its own blocking externs. The
ring's completions now go to an `rt_uop` on the waiting task's stack (many
tasks read one file at once), receives included. Test: `fs_pread` (eight
tasks writing and reading back their regions of one file at once; short
reads at the end; EBADF), passing natively with and without the ring and
through C.

With the ring the helper pool never starts: the server ran 2 threads (the
second io_uring's own worker, for `fdatasync`, which the kernel always
hands to one) against 33.

**Measured** (`bench/sock/pgsel.sh`, `LEXDB_CACHE_MB=64` so most selects
miss, Unix socket, 8 s runs, averages of two rounds; the server's CPU per
operation from `/proc`, every thread):

| Selects, clients | epoll and the pool | io_uring |
|---|---|---|
| 1 | 6,980/s, 88.6 us | 8,340/s (+20%), 49.2 us (-44%) |
| 8 | 24,480/s, 55.6 us | 28,050/s (+15%), 34.3 us (-38%) |
| 32 | 26,660/s, 52.4 us | 30,730/s (+15%), 31.5 us (-40%) |

| Updates (a commit each), clients | epoll and the pool | io_uring |
|---|---|---|
| 1 | 760/s, 514 us | 800/s, 192 us (-63%) |
| 8 | 3,500/s, 172 us | 3,440/s, 84 us (-51%) |
| 32 | 7,150/s, 128 us | 6,990/s, 60 us (-53%) |

Commits are bound by the drive's flush (about 1.3 ms here), so their rate
does not change; the CPU does, most of it the pool's helpers (spinning
for jobs, futex wakes) and the eventfd's trips through the loop. A read
that misses costs the SQL thread one queued SQE instead of a job handed
to another thread.

The crash test (`tests/lexdb/crash.py`, 20 rounds of SIGKILL and SIGTERM
under load, killed again during recovery) passes with `LXL_URING=1` and
without.

**One server per data directory.** The first run of these benchmarks
started the next server while the last still wrote its shutdown
checkpoint (the script waited 0.3 s after SIGTERM); the new one met a
page in the middle of being written (`page 76: type 5`) and refused to
open. Nothing was damaged: copies of the directory opened in both modes,
and the balance column's sum equalled the commits the three servers had
logged (12,003 + 11,782 + 128,420 = 152,205). But two servers writing one
directory would corrupt it, and nothing stopped one. Now lexdb takes an
exclusive `flock` on `DATADIR/lock` before opening the store and exits 1
("in use by another lexdb") when it cannot; the kernel drops the lock
when the process ends, however it ends. `crash.py` checks that a second
server is refused. The script now waits for the old server to exit.

**Not done (steps 2 to 4):** why one client over a socket is 4 to 8%
slower through the ring (9.57); the ring as the default where the kernel
allows it, with both modes in the gate; socket writes through the ring.

### 9.59 Step 2 so far: the one-client gap; what to measure on bare metal

Step 2 of 9.58's plan: why one client over a socket is slower through the
ring (9.57: 4 to 8%). Unfinished; the user is moving development to a
machine running Linux directly on a dedicated NVMe (PCIe 3) drive, so the
rest is better measured there.

**Not the kernel's io_uring.** `sockbench`, one client waiting in `poll`,
13 us of work a message, three runs each (round trip in us):

| | epoll | io_uring | io_uring, POLL_FIRST |
|---|---|---|---|
| Unix | 74.1, 71.7, 70.7 | 76.9, 70.5, 73.4 | 79.1, 70.9, 73.1 |
| TCP | 256, 259, 237 | 280, 212, 215 | 232, 225, 220 |

No gap beyond the noise (about 5% over Unix sockets, 10% over TCP).

**In lexdb it is small and real over a Unix socket only** (pgsel.sh, one
client, warm cache, 6 s runs, three rounds, the server restarted for each):

| | epoll | io_uring |
|---|---|---|
| Unix, selects/s | 12,203, 12,247, 11,760 | 11,828, 11,637, 11,751 |
| Unix, server CPU a select | 50.0 us | 46.9 us |
| TCP, selects/s | 4,506, 4,010, 3,759 | 3,858, 4,093, 4,204 |

About 2.5 us more per round trip (of about 83), with 6% less CPU; over TCP
nothing beyond noise. Another series: epoll 12,922, 13,192, 13,031;
io_uring 12,828, 12,441, 12,809. `IORING_RECVSEND_POLL_FIRST` on the
receive (a throwaway build) did not help: 12,442, 12,579, 12,089. So the
2.5 us is in how the runtime meets the kernel on the wake-up path, not in
the receive's first attempt.

**Tracing it** (`bench/sock/trace1.sh`: tracefs, 0.3 s of one warm client,
system calls, wakeups and switches of both processes, io_uring events).
One io_uring capture so far, on a cold cache, so indicative only: per
request the server waits; about 14 us later pgbench's send queues the
receive's completion (`io_uring_task_add`); the server is running and has
completed it 25 to 28 us after that (the wake-up, about 15 us of it the
IPI under WSL2, 9.56); it then works about 34 us before queueing the next
receive. Two traps met: under WSL2 the distro's pids are not the kernel's,
so filter by process name; and warm the cache first (an epoll capture had
0.24 `pread`s a request). Tracing itself slows both modes (7,900 and
8,900 selects/s under it), so compare its intervals, not its rates.

**Next, on the new machine (bare metal, NVMe PCIe 3):**
1. `sockbench` with sleeping and with spinning clients, and IPIs a message:
   wakeups should cost about a microsecond, not 15 (9.56).
2. `pgsel.sh`, both modes, TCP and Unix, 1, 8 and 32 clients; again with
   `LEXDB_CACHE_MB=64`, and `QUERY=upd`. A consumer drive without
   power-loss protection still flushes in milliseconds (the paper's Figure
   9: 1.6 ms), so commits stay flush-bound.
3. The one-client gap, with `trace1.sh` in both modes; it may be gone with
   cheap wakeups.
4. `tests/lexdb/crash.py` with and without `LXL_URING=1`.
5. Then step 3 (the ring by default where the kernel allows it, both modes
   in `tools/gate.sh`) and step 4 (socket writes through the ring).
6. Possible there and not here: IOPOLL for the data file (O_DIRECT on
   ext4 with NVMe poll queues, `nvme.poll_queues=N` at boot; a second ring,
   since an IOPOLL ring cannot wait on sockets); the paper measured +21%.


### 9.60 On bare metal: wakeups are cheap; commits waited for the scheduler

9.59's list, run on the new machine: Linux 7.2 directly on the hardware,
16 CPUs, `/home` on btrfs over dm-crypt on an NVMe drive. gcc 16 there
builds `libgcc.a` with `-fno-plt`: its `__fixdfti` calls `__fixunsdfti`
through the GOT, which `gen_rtx.py` now relaxes to a direct call or jump,
as a linker does (`rtx.lxl` changes with the gcc anyway).

**`sockbench`, one client, 13 us of work a message** (round trip in us,
three runs each):

| | epoll | io_uring |
|---|---|---|
| Unix, client sleeping | 21.0 to 21.5 | 20.6 to 20.9 |
| TCP, client sleeping | 24.2 to 24.5 | 24.3 to 24.5 |
| Unix, client spinning | 18.4 | 18.4 to 18.6 |
| TCP, client spinning | 22.4 | 22.4 to 22.6 |

A wakeup costs a few microseconds where WSL2 took about 60 (71 to 74 us
over Unix, 237 to 280 over TCP, 9.59); 0.03 to 0.3 function-call IPIs a
message. Loopback TCP is no longer ten times slower than a Unix socket.

**`pgsel.sh`** (6 s runs; warm cache 3 rounds, the others 2; averages):

| | epoll | io_uring |
|---|---|---|
| Warm, Unix, 1 client | 86,100/s, 8.3 us | 79,400/s, 8.6 us |
| Warm, Unix, 8 and 32 | ~150,000/s, 6.6 us | ~170,000/s, 5.9 us |
| Warm, TCP, 1 | 62,000/s, 9.4 us | 63,100/s, 9.3 us |
| Warm, TCP, 8 and 32 | ~114,000/s, 7.4 us | ~120,000/s, 7.0 us |
| `LEXDB_CACHE_MB=64`, Unix, 32 | 118,000/s, 16.9 us | 99,000/s, 9.2 us |
| Updates, Unix, 1 | 1,310/s, 358 us | 1,260/s, 182 us |
| Updates, Unix, 32 | 21,700/s, 33 us | 17,600/s, 26 us |

Five to seven times WSL2's rates. The warm io_uring rows at 8 and 32
clients are rounds 1 and 2: the third came in 15% low in every row
through the ring (144,000 and 137,000 over Unix); the one-client rerun
below did not repeat it.

**The one-client gap (step 2) is the wakeup.** `trace1.sh`, both modes,
warm: a request's round trip is 14 us with epoll, 16 through the ring.
The server's own part is 1 us shorter through the ring (no `read`), but
with epoll it is woken inside pgbench's `send`, and through the ring 2 us
later: the receive's completion is queued as task work
(`io_uring_task_add`), and the waiting thread woken from that. Polling
before sleeping closes it (one client, 5 s, three rounds each):

| | epoll | io_uring | epoll, 20 us | io_uring, 20 us |
|---|---|---|---|---|
| Unix | 85,600/s, 8.4 us | 79,400/s, 8.6 us | 95,700/s, 10.4 us | 96,400/s, 10.3 us |
| TCP | 61,200/s, 9.7 us | 63,100/s, 9.2 us | 72,000/s, 12.5 us | 72,700/s, 12.4 us |

Here, unlike WSL2, spinning pays: the next request comes back within
20 us. It costs about 25% more CPU a select, so it is still not a
default; the adaptive shape of 9.57 is.

**Commits through the ring were slower: the scheduler, not the kernel.**
With 32 clients, updates ran at 17,600/s through the ring against 21,700
with epoll. Traced (fdatasync and pwrite, or the ring's FSYNC and WRITE,
2 s at 32 clients):

| A flush | epoll and the pool | io_uring |
|---|---|---|
| fdatasync | 638 us | 632 us |
| the log write | 37 us | 147 us |
| a flush's end to the next's start | 64 us | 231 us |

Two causes. First btrfs: an O_DIRECT write to a copy-on-write file must
allocate, so it cannot be issued without blocking and the ring hands
every log write to an io-wq worker (`io_uring_queue_async_work ... WRITE,
hashed queue`); zeroing a segment ahead (`openSeg`) does not help on a
copy-on-write file system. A data directory with copy-on-write off
(`chattr +C` on the empty directory) removes that: the write is issued
inline, and both modes commit faster (epoll 26,400/s at 32 clients).
But the ring still lagged (19,900/s), its write still taking 160 us.

Second, and the main one: the loop looks at the ring only when it would
sleep or every 64 task switches (`rt_next`). With 32 sessions runnable it
never sleeps, so the log write's SQE waited up to 64 switches to be
submitted, and its completion up to 64 more to be reaped; then the
woken writer queued behind every runnable session. The helper pool starts
a job at once on another thread. Now a file operation is submitted when
it is queued if other tasks are runnable (one `io_uring_enter`, as the
pool's futex wake was one system call), and a file operation's
completion wakes its task to run next (`rt_wake_front`). Measured
(no-COW directory, Unix, 6 s, two rounds):

| Updates, 32 clients | /s | CPU an update |
|---|---|---|
| epoll and the pool | 26,200 | 25.7 us |
| io_uring before | 19,900 | 17.6 us |
| submitted at once | 21,300 | 17.7 us |
| polled every 8 switches with a file operation out | 22,400 | 17.6 us |
| both | 23,600 | 17.7 us |
| at once, completions first | 25,600 | 17.7 us |
| all three | 25,800 | 18.0 us |

The third and fourth together are the change: the same commit rate as
epoll for 30% less CPU, the write back to 49 us. Polling more often adds
nothing beyond noise and is not kept. At 8 clients every variant is
within noise of the others (6,100 to 6,800/s). Cache-missing selects
are unchanged by it (`LEXDB_CACHE_MB=64`, Unix, 32 clients: 100,000/s at
9 us before and after).

**Cache-missing selects with many clients: one thread's limit.** At 32
clients the ring serves 100,000 selects/s at 9 us of server CPU each,
epoll and the pool 118,000 at 17 us. The ring's 9 us are all on the one
loop thread, which is then busy (0.9 of a CPU); the pool spreads its
`pread`s over helper threads. More throughput through the ring needs more
than one loop (task.workers), not a cheaper read.

The crash test passes, 20 rounds each, with and without `LXL_URING=1`.

**A cancelled read and the end of the stream.** `net_read_cancel` failed
natively with `LXL_URING=1` on Linux 7.2, with the runtime as committed
too: its reader, parked in a receive, is cancelled as its scope ends, and
the scope's end also closes the peer. Here the receive's completion with
the end of the stream (res 0) comes before the cancel's, and the runtime
returned any res >= 0 as data that arrived meanwhile, so the reader saw
`read 0`, not the cancellation. Bytes must be returned (they were taken
from the socket); the end of the stream need not be (it consumes
nothing, a later read sees it again). Now only res > 0 is. The kernel
itself completes a cancelled receive with -ECANCELED (a liburing probe).

**The tests on this machine.** Two library tests differ for reasons of
the machine, not the runtime: `tls_memory` (OpenSSL 3.6 appends "; record
layer failure" to the bad-MAC error) and `tz_zones` (the system's tzdata).
lexdb's tests hit the conformance runner's 20 s compile limit: gcc 16
takes 24.5 s for one test's 4.5 MB of C; with a longer limit all 62 pass,
with and without the ring.

**Next:**
1. Step 3: the ring by default where the kernel allows it, both modes in
   `tools/gate.sh`. The commit regression is gone; the one-client gap (2
   us over a Unix socket) remains, and adaptive polling is its answer.
2. Adaptive polling before sleeping (9.57's shape).
3. Step 4: socket writes through the ring.
4. IOPOLL for the data file needs ext4 or a raw partition (this
   `/home` is btrfs over dm-crypt) and `nvme.poll_queues` at boot.
5. Should lexdb set copy-on-write off (`FS_NOCOW_FL`) on its data
   directory when it makes it on btrfs? It gives up btrfs's checksums for
   those files; lexdb's pages carry their own CRC32C.

### 9.61 Copy-on-write off for the data directory; the gate on gcc 16

Decided (the user, 2026-11-11: what lexdb checks itself the file system
need not check too). At start, after making DATADIR, lexdb sets
FS_NOCOW_FL on it (`FS_IOC_GETFLAGS`, `FS_IOC_SETFLAGS`), so files
created in it are written in place: on btrfs an O_DIRECT write then need
not allocate, io_uring issues it inline, and the flush is cheaper (9.60:
commits at 32 clients 21,700/s to 26,400 with epoll). btrfs keeps no
checksums for such files; lexdb's pages carry CRC32C, and its log
records theirs. A file that already has data keeps copy-on-write (the
kernel converts only empty files), so an existing directory gains it for
new log segments only. Other file systems refuse the flag (ext4,
EOPNOTSUPP; tmpfs, ENOTTY) and every failure is ignored. Checked on
btrfs with both backends: the directory, `lock`, `data.lxdb` and
`log.1` all have it.

The gate's failures on this machine are fixed in the tests: `tls_memory`
compares the first of OpenSSL's reasons (3.6 adds "; record layer
failure"); `tz_zones` no longer has EST5EDT, which distributions build
differently (a link to America/New_York, with EWT in 1942-45, or the old
rule-based zone; `gen_tz.py` still draws its instants, so the other
zones' stay as they were); and the conformance runner allows 90 s to
compile (gcc 16 takes about 25 s for a lexdb test).

### 9.62 Cache-missing selects: where the loop's time goes; reads to io-wq when busy

9.60 left the ring behind epoll and the pool on cache-missing selects with
many clients (`LEXDB_CACHE_MB=64`, Unix, 32 clients: 101,000/s against
120,000), though it costs half the CPU a select: all of it is on the one
loop thread, which is then the bottleneck.

**Profile** (`perf record -g` of the server, 4 s at 32 clients through
the ring; lexdb's own functions named from `LXL_NATIVE_MAP`):

| The loop thread | |
|---|---:|
| lexdb (SQL, decoding, the wire), spread thin: the top function 2.8% | 55% |
| reads from the drive: submitting (iomap, btrfs, the block layer, plug flush) | 16% |
| the drive's completions: interrupts and softirqs on this CPU | 8% |
| `sendto` (replies) | 10% |
| receives (requests) | 7% |
| system call entry and exit, the ring's wait | 2% |

Within the reads, pinning the buffer's pages costs 0.5% and the file's
lookup (fget, fput) 0.6%: registered buffers and files, the obvious
io_uring step, would save about 1%, and are not done. The I/O scheduler
(kyber, this distribution's default for NVMe) costs 2.4%, dm-crypt 2.7%.

**Reads to io-wq when the loop is busy.** A read queued while other tasks
are runnable now carries IOSQE_ASYNC: an io-wq worker issues it, so the
block layer's work, and the drive's interrupt, which comes on the CPU that
issued the read, leave the loop thread; the completion reaches it as task
work as before. With nothing else runnable the read is issued inline, the
quicker way for the one waiting. Unix, `LEXDB_CACHE_MB=64`, 6 s, two
rounds (server CPU from `/proc`, every thread, io-wq's included):

| Selects, clients | epoll and the pool | ring | ring, async when busy | ring, async always |
|---|---|---|---|---|
| 1 | 28,700/s, 38 us | 29,900/s, 13 us | 29,900/s, 13 us | 28,800/s, 14 us |
| 8 | 102,000/s, 18.5 us | 103,400/s, 9.0 us | 120,300/s, 9.5 us | 63,000 and 132,000 |
| 32 | 119,900/s, 17.3 us | 101,400/s, 9.2 us | 126,100/s, 9.6 us | 121,000 and 133,000 |

The ring now leads at every client count, at half the CPU. Always async
was erratic and is not kept. Writes async too (the log's) did not help
updates (21,000 to 24,600/s at 32 clients against 23,500 to 26,000 with
reads alone) and are not kept.

Tests: the quick gate passes; the library's natively with `LXL_URING=1`;
lexdb's; the crash test in both modes.

### 9.63 Checkpoints write runs of pages, several at once; the log's flush not linked

A commit writes no pages: its records join the log writer's batch, and
the writer writes each batch as one frame with one write, then one
fdatasync (at 32 clients about 15 commits a flush). Pages go to the data
file at checkpoints, and `finishCheckpoint` wrote them one at a time,
each write waited for before the next was queued: one write in flight,
a round trip (40 to 50 us on NVMe) per page.

**Now** (`writeCheckpointPages`): the pages sorted by number, in runs of
consecutive pages (at most 64, 256 KiB), each run one write
(`File.writePages`, one aligned buffer), 16 runs at once (tasks in a
scope). A checkpoint may hold every page in the cache (a quarter of the
memory by default), so it is never encoded whole: only the runs being
written are, at most 16 * 64 pages (4 MiB, and as much again in the
writes' aligned buffers), where encoding them all first would have held
a second copy of the checkpoint. A page listed twice is written once, as
its later entry (as the writes in order left it).

Measured (the shutdown's checkpoint, time from SIGTERM to exit, two
rounds; the no-COW directory):

| | after a 1M-row insert (contiguous pages) | after 30 s of random updates, through the ring |
|---|---|---|
| a page at a time (before) | 1.17, 1.18 s (epoll 1.02, 1.03) | 0.26, 0.26 s |
| runs, one at a time | 0.33, 0.42 s | 0.18, 0.32 s |
| runs, 16 at once | 0.31, 0.32 s | 0.16, 0.13 s |
| 32 at once | 0.31, 0.32 s | 0.14, 0.19 s |
| 64 at once | 0.32, 0.31 s | 0.14, 0.14 s |

Contiguous pages gain from the runs; scattered ones from the writes in
flight too. 32 and 64 are no faster than 16. Update rates do not change
(the table here is about 3,000 leaf pages, so its checkpoints are small).

**Not done: the log's flush linked to its write.** A `pwriteSync` (the
write and an fdatasync linked with IOSQE_IO_LINK, one submission, the
writer woken once) was built and measured: a log write to the next took
591 us against 597 (traced, 32 clients), and update rates were within
noise. Since 9.60 the writer runs 13 us after its flush completes, so
the round trip linking saves was a few microseconds. Not kept.

**Not done: I/O straight from lexdb's arrays.** A vectored write (or
read) of lexdb's own page arrays would save the copy into an aligned C
buffer, but O_DIRECT here needs 4 KiB-aligned memory (dm-crypt's
`dma_alignment` is 4095; btrfs reports no STATX_DIOALIGN), and arrays
are not page-aligned. With aligned page arrays from the runtime it could
be done, but it is not worth it: by the profile's call stacks (9.62) the
read path's own buffer and copies cost under 1% of the loop thread
(`File.read`'s aligned buffer 0.40%, `Store.load`'s copies 0.23%, the
body string's allocation 0.20%); the rest of `malloc`, `memcpy` and
`free` (4.6% together) is the SQL engine's. And a cached node cannot
keep its page without a copy: a string's bytes follow its reference
count in one block, so a page's bytes cannot start 4 KiB-aligned with
the count before them unless each page wastes most of another 4 KiB, or
strings change representation.

### 9.64 Adaptive polling before sleeping, by default

9.60 left one client over a Unix socket 7% slower through the ring than
with epoll (the wakeup's 2 us), and a fixed 20 us of polling before
sleeping closing it, and more, for about 25% more CPU a select. A fixed
window is wrong when requests come further apart: the loop looks for
nothing, then sleeps anyway.

**First try: grow and shrink** (KVM's halt polling): after a sleep, the
window doubles (from 10 us, to at most 50) when the next event came
within the maximum, and halves (to 0 below 10 us) when it did not. Busy
clients kept the gain, but paced ones (`pgbench -R`, one client, Unix,
6 s) still paid for it, since pgbench's gaps are exponential and a share
of them is always short:

| One paced client, server CPU a select | no polling | fixed 20 us | grow and shrink |
|---|---|---|---|
| 20,000/s (gaps of 50 us on average) | 8.8 us | 17.8 us | 12.6 us |
| 5,000/s (200 us) | 11.6 us | 26.5 us | 14.3 us |
| 1,000/s (1 ms) | 28.5 us | 43.7 us | 33.4 us |

Latency did not improve with any of them (0.054 to 0.056 ms at
20,000/s): a paced client sends on its schedule, not on the reply.

**Kept: the window that catches most gaps.** The loop remembers its last
32 idle gaps (from finding nothing to run to the event that ended it,
whether found by polling or after sleeping), and polls for the least
multiple of 10 us, up to 50, that would have caught 80% of them; when
none would, it does not poll. A client waiting on its reply (gaps of
about 15 us, every time) gets a window of 20 us; scattered or long gaps
get none.

| | no polling | fixed 20 us | adaptive |
|---|---|---|---|
| paced 20,000/s, CPU a select | 9.20 us | | 9.18 us |
| paced 5,000/s | 11.31 us | | 11.71 us |
| paced 1,000/s | 32.21 us | | 29.30 us |
| warm, one client, Unix (ring) | 79,300/s, 8.7 us | 95,500/s, 10.4 us | 94,300/s, 10.6 us |
| warm, one client, TCP (ring) | 62,600/s, 9.4 us | 72,200/s, 12.4 us | 71,800/s, 12.5 us |
| warm, one client, Unix (epoll) | 85,200/s, 8.5 us | | 94,000/s, 10.6 us |
| warm, 8 and 32 clients | | | unchanged (the loop never idles) |
| `LEXDB_CACHE_MB=64`, one client (ring) | 29,900/s, 13.1 us | | 30,700/s, 14.6 us |
| updates, 1 to 32 clients (ring) | | | unchanged (gaps are flushes, ~600 us) |

With it, one client is faster through the ring than with epoll without
it, in both transports. It is now the runtime's default (native backend,
both modes): `LXL_SPIN_US=N` polls a fixed N us, `0` never, `aN` adapts
up to N us.

Fixed later (2026-12-05): the poll also stops when a helper finishes a
blocking call. It looked only at the ring or epoll, so a task waiting on a
step of SQLite (a job on the helper pool, which wakes the loop through the
eventfd only when the loop sleeps) cost a whole window each time, and the
window, measured from that wait, never shrank. lxa, which reads its
transcript a step at a time, spent four fifths of its CPU there: a turn of
five model steps in a 2,700-entry session took 1.7 s of CPU, and 0.4 s
after the fix (the same as `LXL_SPIN_US=0`). The pool's round trip in
`bench/tasks.lxl` (no sockets, so no poll) is unchanged.

### 9.65 io_uring by default; both modes in the gate

Step 3 of 9.58's plan. With 9.60 to 9.64 the ring is ahead of epoll and
the helper pool everywhere measured on this machine, at less CPU:

| | epoll and the pool | the ring |
|---|---|---|
| warm selects, 8 and 32 clients, Unix | ~148,000/s, 6.8 us | ~170,000/s, 5.9 us |
| warm selects, one client, Unix (with 9.64's polling) | 94,000/s, 10.6 us | 94,300/s, 10.6 us |
| `LEXDB_CACHE_MB=64`, 32 clients | 119,900/s, 17.3 us | 126,100/s, 9.6 us |
| updates, 32 clients | ~25,500/s, 26 us | ~25,800/s, 18 us |

So the native runtime now uses the ring unless `LXL_URING=0`. Where the
kernel will not set one up (before 6.1, `kernel.io_uring_disabled`, a
seccomp filter as containers have), it falls back to epoll and the pool
as before: checked by running lexdb under a systemd unit with
`SystemCallFilter=~io_uring_setup` (no ring, the 32 helpers, queries
answered). The C backend's runtime stays with epoll.

`tools/gate.sh quick` runs the native library tests a third time with
`LXL_URING=0`, so both modes are gated; the other native steps now run
through the ring. The benchmark scripts' `epoll` mode sets `LXL_URING=0`.

Left of the plan: step 4, socket writes through the ring.

### 9.66 Socket writes through the ring: measured, not kept

Step 4 of 9.58's plan. A send through the ring saves a system call only
if the task does not wait for it: the reply's bytes copied, a SEND queued
(MSG_WAITALL), the write returned at once, and the SEND submitted with
the next receive in the loop's next `io_uring_enter`. A prototype did
that for writes up to 64 KiB, one SEND in flight a socket (a second
write waited for the first), errors kept for the socket's next write.
Warm selects (`pgsel.sh`, 5 s, two rounds, the ring and 9.64's polling):

| | sendto | queued SEND |
|---|---|---|
| one client, Unix / TCP | 94,500 / 71,200/s | 93,800 / 70,400/s |
| 8 clients, Unix | 170,300/s, 5.87 us | 172,800/s, 5.77 us |
| 32 clients, Unix | 167,100/s, 5.96 us | 171,200/s, 5.83 us |
| 32 clients, TCP | 120,000/s, 6.93 us | 123,900/s, 6.79 us |

2 to 3% with many clients, a little worse with one. Most of `sendto`'s
cost (10% of the loop thread, 9.62) is the socket's work, copying into
the peer's buffer and waking it, which the ring does on the same thread
when it submits; only the system call's entry and exit go. A real
version needs per-socket ordering of queued sends, a cap on queued bytes
(backpressure when the peer does not read), errors reported later, the
queue drained at exit and across `task.workers`' fork, write deadlines
(`writeFor`, `writeStalled`), and a completion that cannot be confused
with a later socket on the same descriptor. That is not worth 2 to 3%.
Not kept; writes stay `sendto`.

That ends 9.58's plan: the ring is the default (9.65), with file I/O
through it (9.58), commits keeping up (9.60), reads off the loop when it
is busy (9.62), checkpoints in runs (9.63) and adaptive polling (9.64).

### 9.67 Against PostgreSQL 18, on bare metal

`bench/sock/vspg.sh`: lexdb and PostgreSQL 18.6 on the same machine (16
CPUs, NVMe, btrfs over dm-crypt), the same data and Unix sockets, both
data directories with copy-on-write off. PostgreSQL: shared_buffers 4GB,
otherwise its defaults (fsync and synchronous_commit on); lexdb: its
defaults (io_uring, adaptive polling). Both hold all the data in memory.
Each server is a transient systemd user service and its CPU is its
cgroup's, PostgreSQL's backends included. Three rounds of 10 s; the five
aggregate queries' results are the same on both (checksummed).

| pgbench, 1M rows | lexdb | PostgreSQL | lexdb / PG |
|---|---|---|---|
| point selects, 1 client | 94,700/s, 10.5 us | 80,100/s, 8.5 us | 1.18x |
| point selects, 8 clients | 173,900/s, 5.7 us | 489,800/s, 11.4 us | 0.36x |
| point selects, 32 clients | 172,300/s, 5.8 us | 710,900/s, 14.6 us | 0.24x |
| updates, 1 client | 1,663/s, 92 us | 1,669/s, 87 us | 1.00x |
| updates, 8 clients | 6,690/s, 35 us | 6,900/s, 60 us | 0.97x |
| updates, 32 clients | 26,140/s, 17.5 us | 26,810/s, 50.7 us | 0.98x |

| Query on t (1M rows), ms, best of 5 | lexdb | PG, one core | PG, parallel |
|---|---:|---:|---:|
| `count(*)` | 13.9 | 19.4 | 11.4 |
| 4 aggregates `WHERE n > 10` | 36.8 | 58.9 | 25.9 |
| `sum(v)` with three conditions | 42.2 | 46.1 | 21.8 |
| `GROUP BY g`, 3 aggregates | 47.4 | 86.4 | 36.4 |
| `GROUP BY n WHERE v % 2 = 0` | 35.1 | 59.3 | 33.9 |

| Load, 1M rows (INSERT ... generate_series) | lexdb | PostgreSQL |
|---|---:|---:|
| acct (2 ints) | 1.49 s | 0.87 s |
| t (4 ints and a text) | 2.52 s | 1.45 s |

- **A select's CPU:** lexdb's is half PostgreSQL's under load (5.7 us
  against 11.4 to 14.6); with one client PostgreSQL's is lower (8.5
  against 10.5, of which about 2 us is lexdb's polling).
- **Throughput with many clients** is PostgreSQL's: a process per
  connection on 16 CPUs (at 32 clients about 10 CPUs busy), against
  lexdb's one loop thread. One client: lexdb 18% ahead.
- **Commits** are the drive's: the same rate within 3%, lexdb at a third
  of PostgreSQL's CPU an update with many clients.
- **Aggregates:** ahead of PostgreSQL on one core on all five (1.1 to 1.8
  times); against its default two workers behind on four (1.2 to 1.9
  times), level on one.
- **Loads:** PostgreSQL 1.7 times faster.

### 9.68 A read-only replica on the same machine: design, and the page cache

The user asked whether read-only transactions could run beside the SQL
thread. Lexell has no threads (reference counts are not atomic and the
allocator is per process), so the step is a second process: one master
(read-write) and one read-only replica, on the same machine and data
directory, with clients choosing at connection time (as PostgreSQL's
`target_session_attrs=read-write` / `read-only`). The user's worry is
that the page cache would be held twice. This note measures that cost
and designs around it. Nothing is built yet.

**What the cache costs now** (the 9.67 data: acct and t, 1M rows each;
a cache of 4 GB, so everything read stays; RSS of the process):

| | RSS |
|---|---:|
| started | 3 MB |
| acct read whole | 62 MB |
| acct and t read whole | 146 MB |
| their pages on disk (live; estimated: 2.0M of the 3.0M keys on valid leaf pages, the rest in free pages) | about 62 MB |

Decoded nodes take about 2.4 times their pages: per key, a `str` for
the key and the value, and the arrays (`nodeCost`: 64 bytes a key plus
the entries, 9.13). A second process caching the same data would double
the larger number.

**Misses served by the kernel's page cache.** Variant: the page file
opened without `O_DIRECT` (log segments unchanged), so a page not in
lexdb's cache is copied from the kernel's page cache, which every
process on the machine shares. pgbench point selects on acct, 8 s
(CPU from `/proc`, every thread of the process):

| page file, lexdb cache | 1 client | 8 clients | RSS |
|---|---|---|---:|
| O_DIRECT, 4 GB (now) | 95,600/s, 10.4 us | 173,800/s, 5.7 us | 62 MB |
| buffered, 4 GB | 95,300/s, 10.5 us | 173,600/s, 5.7 us | 62 MB |
| buffered, 32 MB | 72,300/s, 13.8 us | 110,000/s, 10.4 us | 26 MB |
| buffered, 8 MB | 68,500/s, 14.5 us | 99,400/s, 11.7 us | 11 MB |
| O_DIRECT, 8 MB (from the drive) | 53,500/s, 21.8 us | 97,800/s, 13.2 us | 11 MB |

- Buffered costs nothing when the cache holds everything.
- With 8 MB nearly every select misses its leaf. A miss from the kernel
  costs about 4 to 6 us of CPU: the read, CRC, decode and install. The
  kernel's part (`filemap_read`, the copy) is under 5% of the profile.
- These reads still went through io_uring's worker threads (the profile
  shows `io_worker_handle_work`). `IOSQE_ASYNC` is set when other tasks
  are runnable (9.62), which suits the drive. A page already in the
  kernel's cache would complete inline without it, so a buffered page
  file should not force it. Not yet measured.

So the kernel can be the one shared copy, in page form (1x), with a
small decoded cache in each process in front of it. Today one process
holds everything decoded (2.4x). One master and one replica with small
private caches would take less memory than one server does now, at
about 5 us a miss.

**How the replica gets its state: base and delta.** The page file is
written only by checkpoints, and a page is never written in place
(4.1). The log holds rows' after-images (4.6). So the replica:

- **reads the master's pages,** as of a checkpoint (its base: the roots
  from that checkpoint's meta page). Its cache is keyed by page number
  and holds only clean pages. A page stays valid across checkpoints
  until it is freed and reused, so most of the cache survives each one;
- **keeps the rows changed since its base** in a delta per tree: key to
  versions, (batch, value or deletion), sorted by key. A read-only
  transaction is a snapshot at a batch: the newest delta version at or
  below it, else the base tree. Scans merge the two, as transaction
  blocks already merge their own writes over a snapshot (`ownRange`);
- **never writes a page, never checkpoints, and has no dirty nodes.**
  The delta takes about the log since the last checkpoint (at most
  `ckptBytes`, 32 MB, plus the map's overhead).

Rejected: replaying into a B+tree of its own, as recovery does. The
replica could not checkpoint that tree into the master's file, and its
dirty nodes would grow without end. Adopting the master's checkpoints
would need the two trees to split identically, which nothing promises.
Also rejected: a shared buffer pool in shared memory (PostgreSQL's
shared_buffers). That needs atomics and an allocator in shared memory,
and Lexell has neither.

**The stream** (a Unix socket in the data directory, master to replica):

- **Frames,** as written to the log, sent after their flush, so the
  replica only ever sees durable batches. A replica that is behind, or
  just started, reads the segments on disk with recovery's `readFrame`,
  then switches to the socket.
- **Checkpoint n done:** its meta page (roots, the batch it covers B_n),
  and the pages it frees.
- **Back from the replica:** the batch it has applied, and the oldest
  base a live snapshot uses.

**Checkpoints.** A new snapshot uses base n with the delta above B_n.
One begun earlier keeps base n-1. When none is left on n-1, the replica
drops the delta at or below B_n, evicts the pages checkpoint n freed,
and acknowledges. The master reuses those pages, and the log segments
before B_n, only after the acknowledgement. This is the rule it already
keeps for its own snapshots (pages free once no live snapshot reads
them), and LMDB's reader table, across a process boundary. When a
checkpoint rewrites many leaves, the replica rereads them. If checkpoint
pages are written through the kernel's cache, those rereads are copies,
not drive reads. Whether buffered checkpoint writes cost anything has to
be measured.

**Isolation.** A snapshot on the replica sees a prefix of the master's
commit order at a batch boundary, the same thing `durableSeq` gives on
the master (9.16), so read-only transactions there are serializable.
They can lag: a client that commits on the master and then reads on the
replica may miss its own commit by one batch on the socket. For clients
that need it, a session setting could make the replica ask the master
for its durable batch and wait until it has applied it: one round trip
on a local socket. A write on the replica fails with SQLSTATE 25006, as
on a PostgreSQL standby.

**Applying a batch** costs parsing its records and one sorted insert
per row. That is far below the master's work for the same commit:
updates cost the master 17.5 us each, mostly SQL.

**Processes.** `task.workers(2, ...)`: worker 0 the master, worker 1 the
replica, each with its own listener (one replica needs no
`SO_REUSEPORT`). The supervisor restarts either one:

- **The replica crashes:** the master releases whatever it held for it
  when the socket closes.
- **The master crashes:** it recovers on restart. The replica holds only
  flushed batches, so it reconnects from its applied batch. It keeps
  serving meanwhile, falling further behind.

**Elsewhere:**

- LMDB: one writer and readers in other processes share a read-only
  mmap of a copy-on-write B+tree. A reader table pins old pages.
- SQLite WAL: readers find newer page versions through a shared index
  over the log (here, the delta).
- Aurora replicas: they apply the log to the pages they have cached and
  read the rest from shared storage at the right position.
- PostgreSQL standbys: they replay pages into their own copy, normally
  on another machine.

**Next, in order:**

1. A buffered page file without `IOSQE_ASYNC` for its reads, and
   buffered checkpoint writes: measure a miss and a checkpoint.
2. The delta and base read path in one process, tested against the
   store (the same rows at every snapshot).
3. The stream, the acknowledgements, and the replica process.
4. Measure: point selects on the replica beside updates on the master,
   with memory, against one server.

Later, perhaps: search pages in their disk form instead of decoding
them, so the cache is 1x. The pages would be read into memory lexdb owns,
not mapped. A read-only mmap of the page file avoids the worst objection
to mmap in a database (the kernel writing pages back behind the log's
back: Crotty, Leis and Pavlo, "Are You Sure You Want to Use MMAP in Your
Database Management System?", CIDR 2022). The others remain:
- a fault stalls the thread, and here that is every session's;
- an I/O error arrives as SIGBUS;
- eviction is the kernel's, with TLB shootdowns.

Reads through the page cache give the same one shared copy without any
of these.

### 9.69 The page file through the page cache (step 1 of 9.68)

- **`LEXDB_PAGES=buffered`** (`Options.bufferedPages`) opens the page
  file without `O_DIRECT` (`Fs.openBuffered`; `File.Real` carries the
  flag). Log segments stay `O_DIRECT`. Pages, CRCs, writes and flushes
  are unchanged: a checkpoint's pages are written, then `fdatasync`ed,
  then the meta page. The default stayed `direct` until 9.125, which made buffered the only mode and removed `LEXDB_PAGES` and `Options.bufferedPages`.
- **Reads tried inline.** The runtime set `IOSQE_ASYNC` on every read
  issued while other tasks were runnable (9.62), so a page the kernel
  held was copied by an io-wq worker and woke the loop from there. Now
  `fs.pread` lets the kernel try inline: from the page cache it is a
  copy, and a miss goes to io-wq by itself. The new `fs.preadDirect`
  (op 5) keeps the flag for `O_DIRECT` descriptors, and lexdb uses it
  for them.

**Point selects on acct** (1M rows; the page file in the kernel's cache;
CPU per select from `/proc`; 8 s each):

| page file, lexdb cache | 1 client | 8 clients | 32 clients | RSS |
|---|---|---|---|---:|
| direct, 4 GB | 96,000/s, 10.4 us | 171,900/s, 5.8 us | 168,900/s, 5.9 us | 62 MB |
| buffered, 4 GB | 95,900/s, 10.4 us | 172,900/s, 5.8 us | 171,200/s, 5.8 us | 62 MB |
| buffered, 8 MB, through io-wq (9.68) | 68,500/s, 14.5 us | 99,400/s, 11.7 us | | 11 MB |
| buffered, 8 MB, inline | 68,200/s, 14.6 us | 100,700/s, 9.9 us | 85,600/s, 11.6 us | 11 MB |
| direct, 8 MB (the drive) | 53,700/s, 21.8 us | 97,900/s, 13.2 us | 94,000/s, 13.5 us | 11 MB |

Inline saves about 1.8 us of CPU a miss at 8 clients. At 32 clients the
SQL thread now does the copies itself, and with the drive the reads
overlap more, so it is behind.

**Where a miss goes** (perf, buffered, 8 MB, 8 clients; inclusive):

| | share |
|---|---:|
| `Store.load` | 30% |
| `Db.install` | 28% |
| `decodeNode` (`unpack` 8%, itself 7%, slicing 4%) | 19% |
| eviction | 4% |
| the kernel's read (`io_read`) | 5% |
| CRC | 3% |

Decoding is most of a miss: a leaf of acct holds about 200 rows, each
made into a key slice and a value slice to read one. The same decoded
form is why the cache takes 2.4 times its pages (9.68).

**Checkpoints:** updates, 32 clients, a checkpoint every 4 MB of log
(17 in 15 s), two rounds:

| mode | round 1 | round 2 |
|---|---|---|
| direct | 19,800/s, 29.9 us | 20,800/s, 29.7 us |
| buffered | 19,700/s, 30.3 us | 19,200/s, 28.5 us |

The difference is noise.

**Next: decode lazily.** A node read from disk would keep its body and
an array of entry offsets, not a slice per key and value. A key or
value would be sliced only when used, and a node is unpacked into
arrays only when a commit changes it. Search would compare a key
against the body in place. A slice of a str allocates nothing: it is the
same buffer with an offset and a reference (`rt_str_sub`, or
`rt_str_view` without the reference). That would remove most of the decode from a miss and
bring the cache to near 1x. Both the master and the replica need it.
The work is confined to lexdb_page and lexdb_store, about 150 uses of
`keys`, `vals` and `kids`, plus `scanLeaves`' callback, which hands the
executor whole arrays.

### 9.70 Lazy leaves

A leaf read from disk, or written by a checkpoint, is now *lazy*. It
keeps its page's entries as one string (`body`) and, per entry, one int
packing where its key and value are (start and length, 16 bits each:
`ents`). It makes no slice per key or value. The accessors are `count`,
`key`, `val`, `lower` and `valView` (a view: nothing counted). A change
first calls `loosen`, which makes the `keys` and `vals` arrays as before.
Each checkpoint's `repack` makes the leaf lazy again. Internal nodes
are unchanged. A lazy leaf costs `160 + entries + 8 a key`, against 64
bytes a key decoded.

**Scans.** `scanLeaves` hands the executor the leaf, not its arrays.
`bRunInto` takes each row's view once per run (`valView`, kept in an
array of views) and reads it once per column. Two things lost on the way:
- reading the value's lengths from the page for every row and column
  (aggregates 15 to 50% slower);
- a value start per row with `if lazy { body } else { ... }`: the native
  backend made that `str` counted, and so incremented and decremented its
  count at every byte read (aggregates up to 2 times slower).

`lower` compares the first key before searching, since a scan going on
into the next leaf always starts there. That shortcut is why scans are
now faster than before.

**Measured** (the 9.67 data; before: 9.69's build):

| | before | lazy |
|---|---:|---:|
| RSS, acct cached | 61 MB | 38 MB |
| RSS, acct and t cached (about 62 MB of pages) | 145 MB | 96 MB |

| point selects on acct | before | lazy |
|---|---|---|
| all cached, 1 / 8 / 32 clients | 94,900 / 169,900 / 168,000 | 96,100 / 172,100 / 170,400 |
| buffered, 8 MB cache, 1 / 8 / 32 | 67,400 / 98,500 / 86,700 | 76,700 / 117,400 / 105,000 |
| buffered, 32 MB cache, 1 / 8 / 32 | 71,300 / 106,800 / 101,000 | 96,200 / 169,800 / 168,000 (acct fits) |
| O_DIRECT, 8 MB, 1 / 8 (same hour, two runs) | 27,100 / 85,700 | 33,000 / 105,600 |

| aggregates, ms, best of 7, two rounds the same within 0.2 | before | lazy |
|---|---:|---:|
| `count(*)` on t | 15.0 | 12.6 |
| 4 aggregates `WHERE n > 10` | 37.5 | 35.5 |
| `sum(v)`, three conditions | 43.3 | 41.0 |
| `GROUP BY g` | 48.3 | 45.9 |
| `GROUP BY n WHERE v % 2 = 0` | 36.1 | 34.1 |
| `sum(abalance)` on acct | 22.0 | 21.0 |

Updates (32 clients, a checkpoint every 4 MB of log): 20,800 and
20,400/s before, 20,800 and 19,300/s after, at 29.9 to 30.3 us each.

- **Memory:** the cache is now 1.5 times the pages, not 2.3.
- **A miss from the page cache** costs about 2.7 us of CPU, not 4.3.
- **Hits and updates** are unchanged; scans are 5 to 16% faster.

**For the replica (9.68):**
- a 32 MB private cache now holds all of acct;
- one master and one replica, each with a small cache over the shared
  page cache, take less memory than one server did before this note.

**Tests.** `page_codec` checks a decoded leaf is lazy, its `lower` at
five keys, and `loosen`. `store_ahead` reads its leaves through the node.
All 62 lexdb tests, the crash test (20 rounds, direct and buffered) and
the native library tests pass.

**`withCapacity`** (a built-in added for this, at the user's suggestion:
SPEC 11). `bRunInto` used to grow its array of row views by appending.
Lexell had no way to size an array of views ahead, since `array(n, v)`
makes owned values. `var rows: []&str = withCapacity(to - from)` makes an
empty array with that room, rounded up to a power of two. Its element
type comes from where it is used. It is in both runtimes as
`rt_arr_cap`.

| aggregates, ms (as in the table above), two rounds | appending | withCapacity |
|---|---|---|
| round 1 | 12.5 / 35.6 / 41.0 / 46.0 / 34.0 / 21.1 | 12.0 / 34.8 / 40.5 / 45.5 / 33.5 / 20.7 |
| round 2 | 12.5 / 35.6 / 41.5 / 46.1 / 34.1 / 21.2 | 12.2 / 35.0 / 40.8 / 45.5 / 33.4 / 20.7 |

### 9.71 The follower: base and delta, in one process (step 2 of 9.68)

`cmd/lexdb_follow.lxl` is the read side of a replica. It reads the store
from the master's files and changes nothing:

- **Base:** a checkpoint's trees, read from the page file. It keeps its
  own page cache, keyed by page number: lazy leaves (9.70), and internal
  nodes with their children as page numbers. A page is never written in
  place, so a cached page stays right for every checkpoint that names it.
- **Delta:** every batch's rows since the base, read from the log
  segments with recovery's `readFrame`. Per tree, each key has its
  versions by batch (whole values: the log holds rows), and the keys are
  in sorted runs of key numbers. A run merges into the one before it while
  that one is no longer (a binary counter), so a scan merges about log n
  runs. Tree creates and drops are kept by batch.
- **A snapshot** is a batch and a base. A point read takes the newest
  version at or before the batch, else the base. A scan merges the base's
  leaves with the delta's keys in the range. A base value is unescaped,
  and a large value's chunks are read from the base's companion tree, as
  `unstore` does.

**When a checkpoint can serve a snapshot.** A checkpoint takes the trees
as they are, which can include commits in the batch still open, and
replays from `durableBatch + 1`. So its trees can hold a commit that its
replay point does not cover. The meta page now records `covers` (the
batch of the last commit applied when the trees were taken), and a base
serves only snapshots at batches >= it. Files from before this have
`covers` 0, and a follower does not use their checkpoint. The next one
the master writes, at the latest at shutdown, has it.

**What the master keeps for a follower** (`Store.hold(ckpt, seg)`):
- the pages that checkpoints after `ckpt` free stay unused (`heldFree`).
  They are still written into the meta page's free list, so a restart,
  which drops the hold, does not leak them;
- log segments from `seg` on are not recycled.

`holdNow` starts a hold at the durable checkpoint, and every segment, in
one step. The follower then reads the meta page, which may be that
checkpoint or a later one. When no snapshot uses a base but the newest,
the follower lets the older ones go:
1. it evicts the pages the oldest kept base lists as free (the master
   may reuse them from then on);
2. it drops the versions before that base's replay batch;
3. it moves the hold up.

A durable batch missing from the log is now an error, where the follower
used to stop short of it without saying so.

**Tests:**
- `follow_basic`, twice: a follower cache of 48 KB (pages come and go)
  and 16 MB (every page stays, so a page the master reuses must be
  evicted). Each pass runs 80 rounds of concurrent random commits: puts,
  deletes, escaped values, large values, trees created and dropped,
  checkpoints, 64 KB log segments. Each round records every tree and 20
  keys a tree as a master snapshot sees them. The follower runs a round
  behind (twelve, for twenty rounds) and must match the record whole and
  by point reads. Snapshots kept across about a dozen checkpoints must
  still read their state. The page file audits clean at the end.
- `follow_covers` holds the log's flushes so that a checkpoint takes a
  commit beyond its replay point. A follower one batch short must not see
  that commit.

Ten bugs were put back, and each was caught:
- versions read regardless of the batch;
- freed pages kept in the cache;
- an escaped value not unescaped;
- the master ignoring the hold;
- a base used before its covers batch;
- the delta pruned to the newest base;
- creates and drops ignored;
- a deleted key not hiding the base's;
- segments not held;
- `covers` not written.

The last needed `follow_covers`. Segments not held needed smaller
segments and the lag. All 64 lexdb tests and the crash test pass.

**Measured** (one process, the simulated files, everything cached;
100,000 rows, then 20,000 updates in the delta, 18,116 keys):

| | master | follower |
|---|---:|---:|
| point read | 390 to 400 ns | 382 to 393 ns |
| full scan, empty delta | 2 ms | 4 ms |
| full scan, 18,116 delta keys | 2 ms | 9 ms (15 before the runs held key numbers and merged instead of sorting) |

**Next:**
- **Scans:** stream the delta's merge rather than collecting it, and read
  the base's entries without copying them out of the cache.
- **Step 3:** the replica process. Batches come over a socket after their
  flush (with this as catch-up), and hold and the durable batch become
  messages. The executor reads through the follower for read-only
  sessions, and refuses writes with 25006.

### 9.72 The replica process (step 3 of 9.68)

`lexdb --replica DATADIR ADDR...` runs a read-only replica of the master
that serves `DATADIR`. It is a process of its own, with its own TCP port
and Unix socket. Clients choose at connection time: the master's address
for read-write sessions, the replica's for read-only ones. Nothing is
forwarded between them, and no client socket moves.

**Between the two** (`cmd/lexdb_repl.lxl`): a Unix socket in the data
directory, `repl.sock`, carries short lines:

| line | direction | meaning |
|---|---|---|
| `N` | replica to master | the handshake: hold what I will read |
| `C ckpt` | master to replica | held from that checkpoint |
| `D batch ckpt` | master to replica | the log holds batches up to `batch`; the last checkpoint is `ckpt` |
| `H ckpt seg` | replica to master | `Store.hold` |

- The master sends `D` after each flush and each checkpoint, coalesced,
  so a replica that is behind gets the newest only. The replica reads the
  log and the pages itself, and nothing else crosses.
- The replica reads the meta page only when the checkpoint number has
  changed. It used to read it on every poll: two page reads per batch.
- The follower cannot write to the socket from inside its lock, so it
  leaves its newest hold in an outbox (`Link.Remote`), and a task sends
  it.
- At the handshake, a master whose last checkpoint does not record
  `covers` (a new store, or a file from before 9.71) takes one first.
  `covers` is now kept as `covers + 1`, so 0 means not known, and a real
  `covers` of 0 (a new store) is usable.
- **When the replica goes**, the master releases the hold. **When the
  master goes**, the replica stops with exit 1. A master that restarts may
  reuse pages the replica reads, so the replica starts again from scratch.
- One replica at a time, since the hold is one. A replica started again
  retries its handshake until the master has seen the old one go.

**The replica's store** (`openReplica`) has the follower in it
(`Store.fo`). The follower now lives in `lexdb_store`, since Lexell
modules cannot import each other in a cycle.
- **Reads:** `get`, `scan` and `scanBack` (a backward scan, new in the
  follower) are served from a follower snapshot. The transaction takes it
  at its first read (a snapshot or block, at its start) and keeps it to
  its end, so a block on the replica reads one state.
- **Batch scans:** `scanLeaves` answers "not in place", and the executor
  uses its row path.
- **Writes:** the executor refuses writing statements before running
  them, as a PostgreSQL standby does: SQLSTATE 25006, "cannot execute
  INSERT in a read-only transaction". COPY TO and EXPLAIN without ANALYZE
  are allowed. A write that gets past that, such as `nextval`'s, fails at
  commit.
- **Catalog changes** the replica applies are counted for the plan cache
  (`watch`).
- **A snapshot ends when its transaction is dropped.** The SQL layer drops
  some transactions without ending them: a prepared statement's Describe
  reads the catalog in one. That is harmless on the master, whose plain
  transactions pin nothing. On a replica, pgbench's prepared selects left
  two snapshots per connection, pinning the first checkpoint for good. In
  15 s of updates that held 3 checkpoints and 268,777 delta keys, and kept
  the master's pages and log segments; the replica's memory went from
  95 MB to 270 MB. The transaction now holds its snapshot as a `RepPin`
  whose `drop` ends it.

**Measured** (the 9.67 data; master and replica on one machine, each
with its own port; pgbench prepared, 8 s; CPU from `/proc`):

| load | master | replica |
|---|---|---|
| point selects, 8 clients, on the master only | 169,900/s | |
| the same, on the replica only | | 167,400/s |
| both at once, 8 clients each | 163,800/s | 162,900/s |
| updates, 32 clients, on the master | 22,400/s, 4.32 s CPU | applies them: 0.58 s CPU |
| updates on the master, selects on the replica | 21,900/s | 142,900/s |
| updates and selects both on the master | 20,800/s, selects 101,000/s | |

- **Selects:** two processes serve 1.92 times what one does.
- **Selects beside writes:** on the replica they do not slow the master's
  commits, and the replica serves 41% more of them than the master did
  beside its own commits.
- **Applying the master's writes** costs the replica about 2.6 us of CPU
  each, 7% of a core at 22,000 a second.
- **Memory** (RSS, with the page file then `O_DIRECT`, all data cached): 40 MB and 39 MB
  warm. Under updates the master reaches 96 MB and the replica 61 to
  67 MB: one checkpoint's delta, and a 31 MB page cache with 11,892 pages
  evicted as freed in 15 s.

**Tests:**
- `exec_replica` runs SQL on a master and a replica store in one process:
  - twelve queries give the same rows on both;
  - later commits show after a poll, and a block keeps its snapshot;
  - a column added and an index created on the master show on the
    replica, its plans made again;
  - six kinds of write are refused with 25006, and the session goes on;
  - the page file audits clean.
- `follow_basic` checks backward scans of random ranges against the
  master's, and three more bugs put back are caught (a backward scan's
  deletes, its descent, its stop).
- `tests/lexdb/replica.py` runs the two processes through psql:
  - rounds of writes on the master, after each of which the replica must
    give the master's answers;
  - the replica refuses a write every round;
  - every third round it is killed with SIGKILL during the writes and
    started again;
  - the master is killed with SIGKILL halfway: the replica must stop
    (exit 1), and both start again;
  - the master stops with SIGTERM at the end, and the replica with it.

  Four runs passed (12 and 3 × 20 rounds). It needs psql, and skips (77)
  without it.

**Next:**
- a replica that outlives a master restart, if wanted: it would start
  again from the new checkpoint itself, not exit;
- more than one replica: a hold per replica;
- the scans' delta merge (9.71).

### 9.73 Several replicas, under one command

```
lexdb DATADIR ADDR... --replicas N [--replica-addr ADDR...]
```

This runs a supervisor (`task.workers`): worker 0 is the master, workers 1
to N are replicas.

- **Addresses:** the replicas serve `--replica-addr`, by default each
  master address with the port one higher.
  - They share the TCP port: each listens with `SO_REUSEPORT`, and the
    kernel spreads connections by a hash.
  - They share the Unix socket: the supervisor makes it before forking,
    and each worker takes its own copy of the listener, so all accept from
    one queue (`EPOLLEXCLUSIVE`).
- **Restarts:** each worker marks itself ready (`workerReady`) once
  serving, so its later ends never count toward the supervisor giving up.
  - A crashed master is started again. The replicas see the link end,
    exit 1, and are started again with it. A replica waits up to 60 s for
    the master's socket.
  - A crashed replica is started again on its own.
- **Stopping:** SIGTERM or SIGINT to the supervisor stops them all, and it
  removes the replicas' Unix socket.

`lexdb --replica` (9.72) is still there, to run one by hand.

**A hold per replica.** `Store.holds` maps each follower's id to its
checkpoint and segment. The effective hold, which decides what the master
does not reuse, is the oldest, recomputed on each change (`rehold`). A
replica's connection is its id, and its hold goes when the connection
does. `hold` and `holdNow` are follower 0, the one in this process. The
link no longer refuses a second replica.

**Measured** (the 9.67 data; pgbench point selects, prepared, 8 clients
per replica, on the replicas' shared Unix socket; 16 CPUs, which pgbench
shares):

| replicas | clients | selects/s | against one | CPU per replica |
|---:|---:|---:|---:|---|
| 1 | 8 | 167,200 | 1.0 | 1.00 |
| 2 | 16 | 324,700 | 1.94 | 1.00 each |
| 4 | 32 | 538,000 | 3.2 | 1.00 each |
| 8 | 64 | 686,700 | 4.1 | 0.85 to 0.96 |

- **Up to four** the replicas are each a busy core, and the shared socket
  spreads the connections evenly.
- **At eight** the machine runs out: pgbench's 16 threads and the
  kernel share its 16 CPUs. PostgreSQL's best on this machine was 711,000
  (9.67).
- **Over TCP** (`SO_REUSEPORT`), four replicas give 396,000/s, each 0.84 of
  a core. The spread is even; the TCP stack costs more on both sides.
- **Memory:** each replica held 38 to 40 MB with acct cached.

**Tests:**
- `follow_basic` has a second follower with its own hold (`Link.LocalId`).
  It stops at round 10 for 50 rounds with a snapshot open, while the first
  goes on through many checkpoints. Its snapshot must still read round
  10's state, and then it must catch up. Two more bugs put back were
  caught (the newest hold kept, not the oldest; one hold for all), fifteen
  in all.
- `replica.py` adds the supervised form:
  - a master and two replicas, both replicas answering on the replicas'
    port;
  - the master (the worker holding the data directory's lock) killed with
    SIGKILL: the supervisor starts it again, the replicas with it, the
    data intact;
  - a replica killed and started again on its own;
  - a write refused;
  - SIGTERM stopping all of them with exit 0.
- All 65 lexdb tests, the crash test, and `replica.py` with 20 rounds pass.

### 9.74 A connection per user: what a connection costs (a note, nothing built)

The user's thought: databases have needed connection pools between web
servers and themselves because a connection is expensive (PostgreSQL's is
a process). lexdb's is a task in one event loop. Could each real user of a
website have a connection of their own, 10,000 or 50,000 at once?

**Measured** (the master; Unix-socket connections, each through startup
and then idle; RSS of the process; the 9.67 data cached):

| idle connections | RSS | per connection | after one query on each | a query on one, the others open |
|---:|---:|---:|---:|---:|
| 1,000 | 39 to 115 MB | 78 KB | 86 KB | 14 us |
| 10,000 | 112 to 807 MB | 71 KB | 79 KB | 13 us |

Opening 10,000 took 0.5 s.

- **Where it goes:** a connection's read buffer is a 64 KiB array, zeroed
  when the connection opens (`Wire.inBuf`), so it is resident at once:
  most of the cost. The rest is the task's stack (256 KiB reserved with
  `MAP_NORESERVE`, only the pages touched resident), the session, the
  output buffer, and after a query the plan cache. The kernel's socket
  memory is not in RSS.
- **At 50,000:** about 4 GB as it is.
- **What would shrink it:** the read buffer made only while a message is
  being read, or started at 4 KiB, would bring an idle connection to about
  15 to 20 KB (1 GB for 50,000).

**Limits besides memory:**
- Each task's stack is two mappings (the stack and its guard).
  `vm.max_map_count` is 65,530 on many distributions, which caps a process
  at about 32,000 connections (this machine allows 1,048,576). Stacks in
  slabs would lift that.
- File descriptors: the soft limit must be raised to the hard one.
- **A transaction left open by a user** holds a snapshot. On the master
  its old versions are bounded (`snapNodes`); on a replica it holds a
  checkpoint and the master's pages. A pool keeps transactions short by
  itself; a connection per user would want something like PostgreSQL's
  `idle_in_transaction_session_timeout`.
- Throughput is unchanged: one process runs its sessions' SQL on one core,
  so many active users queue on it (replicas spread them).

**For comparison:** PostgreSQL's backend is a process with a few MB of its
own memory, and taking a snapshot costs more as connections grow;
pgbouncer exists for this. SQL Server, and CockroachDB and TiDB (one
goroutine each), also take many connections. So this is not new in
databases, but it is new for a server speaking PostgreSQL's protocol
without a pooler.

Not planned: recorded for later.

### 9.75 Usable by real applications: what four clients need

The user's next aim: lexdb usable by real applications. Four common
clients were pointed at a new lexdb, each doing what a web application
does: create tables, insert with parameters, select, update, transactions,
upsert, introspection. The clients were psycopg 3.3, asyncpg 0.32,
SQLAlchemy 2.1 on psycopg, and node-postgres 8.23, plus psql's `\dt` and
`\d`. The probes are in the session's scratch folder: to become a test.

**What failed, and why:**

| what | client | cause |
|---|---|---|
| almost every CREATE TABLE | all | no `timestamptz` (or `timestamp`, `date`, `time`, `interval`), `bytea`, `real`/`double precision`, `uuid`, `json`/`jsonb`. lexdb has int2/4/8, bool, numeric, text/varchar, and arrays of them. 4.8 planned `timestamptz` and `bytea`; they were never built |
| upsert | psycopg | no `INSERT ... ON CONFLICT` |
| connecting | SQLAlchemy | its first query, `select pg_catalog.version()`: no schema-qualified function names, no `version()` |
| create_all, reflection | SQLAlchemy | `pg_catalog.pg_class`, `pg_namespace` and the rest: no catalog views |
| `information_schema.tables`, `pg_tables` | psycopg | the same |
| `\dt`, `\d` | psql | its catalog queries; `~` (regular expression match) |
| binary results | psycopg (binary=True), asyncpg | "results in binary are not supported" |
| typed parameters | asyncpg | it reads the parameter types lexdb describes and sends values to match: an untyped parameter is text |

node-postgres and psycopg (text format) worked wherever the SQL did.

**A plan, in stages, each tested by these clients:**

1. **Types:**
   - `timestamptz`, `timestamp`, `date`, `time`, `interval`, with
     `now()`, `current_timestamp`, `current_date`, `extract`,
     `date_trunc`, and date and interval arithmetic;
   - `double precision`/`real`, `bytea` (hex output), `uuid`
     (`gen_random_uuid()`), `json`/`jsonb` (validated; `->`, `->>`,
     `@>` perhaps);
   - `char(n)`.

   Each needs: parsing, text input and output, comparison, an
   order-keeping key encoding, a place in the fixed row layout,
   coercion of parameters, and its OID in RowDescription.
2. **SQL that applications use:**
   - `INSERT ... ON CONFLICT (cols) DO NOTHING / DO UPDATE SET ... =
     EXCLUDED.col [WHERE]`;
   - schema-qualified function names;
   - `version()`, `current_schema()`, `current_user`, `string_agg`,
     `array_agg`, `ilike`, `~`;
   - the error codes clients test for (23505 and the rest).
3. **The catalog,** as read-only views made from lexdb's own:
   - `information_schema` (tables, columns, key_column_usage,
     table_constraints);
   - `pg_catalog`: `pg_namespace`, `pg_class`, `pg_attribute`, `pg_type`,
     `pg_index`, `pg_constraint`, `pg_attrdef`, `pg_tables`, `pg_database`,
     `pg_settings` perhaps;
   - the functions their queries call: `pg_table_is_visible`,
     `format_type`, `pg_get_indexdef`, `pg_get_constraintdef`, `obj_description`.

   Enough for SQLAlchemy's create_all and reflection, the usual
   migration tools, and psql's `\dt` and `\d`. 0 left this to be
   decided; the probes decide it.
4. **Authentication and TLS:** SCRAM-SHA-256 (and password), TLS through
   `lib/tls`, as 4.7 planned. Until then lexdb is for loopback only.
5. **Views** (added after 9.81): `CREATE [OR REPLACE] VIEW`, `DROP VIEW`,
   a view's query inlined where it is named, dependencies (a table a view
   reads is not dropped without CASCADE), and their catalog rows
   (`pg_views`, `information_schema.views`, relkind `v`,
   `pg_get_viewdef`, psql's `\dv` and `\d`). Before privileges, because
   views are part of PostgreSQL's privilege model: a view is how a role
   is given some columns or rows of a table, and it reads with its owner's
   privileges.
6. **Privileges** (added after 9.81): owners for tables, views, schemas
   and sequences; GRANT and REVOKE of their privileges (SELECT, INSERT,
   UPDATE, DELETE, TRUNCATE; a schema's USAGE and CREATE; a sequence's
   USAGE); role membership (GRANT role TO role); `relacl`,
   `has_table_privilege` and psql's `\dp` true to them.
7. **Binary formats** for the common types: asyncpg needs them, and JDBC
   and psycopg's binary mode use them. Last, as the user decided after
   9.81.

Added after 9.83, at the user's choice, before binary formats: COPY's speed
and memory (9.84), then what migration tools need (9.85) and row locks
(9.86).

**The values for the new types.** The executor's values (`Val`) are null,
int, bool, numeric and text. Arrays were added as text in PostgreSQL's
text form (9.27), which keeps every value printable without its type. Two
ways for the new types:
- **New kinds of value** (a timestamp as microseconds, a date as days, a
  double, bytes). Exact and fast, but every match on `Val` in the executor
  learns them, and output must know types.
- **Text in a canonical form,** typed by the column, as arrays are (a
  timestamptz as `2026-01-02 03:04:05.123456+00` in UTC, which sorts as
  it compares). Fewer changes; arithmetic and functions parse and format.

The recommendation is new kinds for the time types and doubles (they are
compared, sorted and computed with all the time) and text for json, uuid
and bytea, which are mostly stored and returned.

### 9.76 Dates, times, timestamps and intervals

Stage 1 of 9.75, built on the standard library's new types
(design/time-types.md). `cmd/lexdb_time.lxl` holds PostgreSQL's side: its
input forms, its output (DateStyle ISO, IntervalStyle postgres), interval
text, `extract`, `date_trunc`, `age`, and the arithmetic.

**Types:**
- `date`;
- `time` and `time(p)`;
- `timestamp` and `timestamp(p)` (also `timestamp without time zone`);
- `timestamptz` (`timestamp with time zone`);
- `interval`;
- arrays of each.

`time with time zone` is refused (0A000), as PostgreSQL advises against
it.

**Values** are new kinds of `Val`: `Date` (days), `Time` (microseconds
since midnight), `Ts` and `Tstz` (microseconds) and `Ival` (months, days,
microseconds).
- **The numbers count from 2000-01-01, PostgreSQL's zero point.** That is
  not a limit: a date before it is negative, as a Unix time before 1970 is.
  The range is PostgreSQL's: dates from 4714-11-24 BC to 5874897 AD,
  timestamps to 294276 AD, BC years written " BC". Counting from 2000 is
  what lets the whole range fit 64 bits of microseconds; from 1970 it would
  end about 30 years short. PostgreSQL's binary format is the same numbers.
- `infinity` and `-infinity` are the largest and smallest ints.
- A timestamptz is an instant, shown in the session's zone, which was
  always UTC then (`SET TimeZone` came in 9.95). Input with an offset or a
  zone name (`Europe/London`) is converted, using `tz.instantOf`'s rules.

**Stored:**
- **In rows:** tags 7 to 10 (8 bytes) and 11 (an interval, 24 bytes). One
  function now gives each tag's size (`valSize`), where four copies of
  that rule were. The fixed layout (9.50) does not take them yet: a row
  with one is in the tagged form.
- **In keys:** as integers. An interval's key is PostgreSQL's comparison,
  a month as 30 days, then the time left of a day, so
  `interval '1 month' = interval '30 days'` in an index as in a `WHERE`.

**What PostgreSQL does, done the same:**
- **Coercion and comparison:** input rounded to the column's precision,
  halves away from zero. A date, timestamp and timestamptz compare with
  each other (a date at midnight, a timestamp in the session's zone), and
  a text with any of them is read as the other's type.
- **The operators:**
  - a date and days;
  - a date's difference in days;
  - a date plus a time or an interval;
  - a timestamp or timestamptz plus or minus an interval (months clamped
    to the month's end, then days, then time; a timestamptz's months and
    days in the session's zone);
  - the difference of two date-times, as days and a time of one sign;
  - intervals added, negated, and multiplied or divided by a number, with
    PostgreSQL's spill of fractions and its rounding;
  - `timestamp + '1 day'` reads the text as an interval, and `timestamp -
    '1 day'` as a timestamp, which fails as there.
- **`now()`, `current_timestamp`, `transaction_timestamp()`, `localtimestamp`,
  `current_date`, `current_time`:** the transaction's start (`Txn.now`),
  so they agree within a statement and within a block. `clock_timestamp()`
  is the clock.
- **`extract`/`date_part`:** every field PostgreSQL has, including `epoch`
  (an interval's year as 365.25 days), `julian`, the ISO week, and BC
  years. A date's fields are whole numbers, and it has no time fields
  (0A000). A field nobody has is 22023.
- **The rest:** `date_trunc` (a week starts on Monday), `age` (borrowing
  the earlier date's month's days), `make_date`, `to_timestamp`,
  `isfinite`.
- **Errors:** a well-formed value with no such day or hour is 22008
  (`2026-02-30`, `25:00`); a malformed one is 22007.

**Tests.** `tests/lexdb/time_queries.txt` holds 93 queries: literals and
output at the range's ends and in BC, infinity, precision, the interval
forms (PostgreSQL's words, `hh:mm:ss`, ISO 8601, fractions, `ago`),
casts, every operator, comparisons across the types, `extract` and
`date_trunc` fields, `age`, errors, and the types stored, keyed, indexed,
sorted, aggregated and updated. `tests/lexdb/gen_pg.py` runs them on
PostgreSQL (18.6 here) and writes `exec_time`, which expects PostgreSQL's
answers from lexdb's executor; all 93 agree.

Found on the way:
- the batch decoder (count, filtered scans) had its own copy of the row
  tags and failed on the new ones with XX001;
- the time functions' NULL rule ran for every function, so `coalesce` and
  `ANY` with a NULL gave NULL (7 tests caught it).

**The clients** (9.75):
- node-postgres: everything passes now;
- psycopg: everything with dates does, its timestamptz read as Python
  datetimes;
- still to do: `ON CONFLICT`, bytea, uuid, double precision, `array_agg`,
  the catalog, and binary formats (asyncpg).

All 66 lexdb tests pass. The crash test was not run: storage changed
only in the new tags.

### 9.77 INSERT ... ON CONFLICT

```
INSERT INTO t [AS alias] ... ON CONFLICT [(col, ...) [WHERE pred] | ON CONSTRAINT name]
    DO NOTHING | DO UPDATE SET col = expr, ... | (a, b) = (x, y) [WHERE cond]
```

It works after VALUES, `DEFAULT VALUES` and `INSERT ... SELECT`.

- **The keys that count:**
  - a target's columns choose the primary key or a unique index with the
    same columns, in any order;
  - `ON CONSTRAINT` names one (the primary key is `t_pkey`);
  - DO NOTHING without a target counts every unique key, and DO UPDATE
    needs a target (42601);
  - no key matches the target: 42P10; an unknown constraint: 42704;
  - a target's WHERE (a partial index's predicate) is read and not used.
- **Each proposed row** is made as an INSERT would make it (defaults,
  coercion, NOT NULL and CHECK). Then the rows there are looked up by
  each key, the primary key by its key and an index by its prefix.
  - **DO NOTHING** skips the row.
  - **DO UPDATE** updates the row there through UPDATE's path, so other
    unique keys, CHECKs and foreign keys still hold, and its tree is
    written as an UPDATE's.
- **In DO UPDATE's expressions:**
  - `excluded.col` is the proposed row, `t.col` or `alias.col` the row
    there;
  - a bare name is in both, so ambiguous (42702), as in PostgreSQL; only
    the column SET names stands alone;
  - `DEFAULT` is the column's default;
  - the WHERE decides whether the row is updated (not, if it is not true).
- **A row the statement already inserted or updated,** met again by DO
  UPDATE, is 21000 ("cannot affect row a second time"). DO NOTHING skips
  it.
- **RETURNING** gives the rows inserted and updated, and the tag `INSERT
  0 n` counts both.

`insertOne` is now in three parts: building the row, the conflict and its
update (`conflictOf`, `upsertOld`), and storing it (`storeRow`). COPY uses
it with no conflict clause.

**Tests:** `exec_upsert`, 37 statements generated from PostgreSQL 18.
- **The cases:**
  - DO NOTHING on the primary key, a unique column, and any key;
  - DO UPDATE with EXCLUDED and the row there, and its WHERE true and
    false;
  - RETURNING;
  - a row touched twice, under both actions;
  - ON CONSTRAINT, a two-column key named in the other order, a target no
    key matches, DO UPDATE without a target, an unknown constraint;
  - another unique key's 23505;
  - an alias, DEFAULT, a column list, `(a, b) = (x, y)`, `INSERT ...
    SELECT`;
  - ROLLBACK.
- **The bare-name ambiguity** was found by them: lexdb first made a bare
  name mean the row there, and PostgreSQL refuses it.

`tests/lexdb/gen_pg.py` replaces `gen_time.py`. It makes every test
checked against PostgreSQL (`gen_pg.py CONN [time] [upsert]`), each
suite's queries in one session, so a `BEGIN ... ROLLBACK` across several
queries runs as in the test; `exec_time`'s 93 answers came out the same.

Run: `exec_upsert`, `exec_time`, and the INSERT tests one by one
(`exec_sql`, `exec_returning`, `exec_unique`, `exec_fkey`,
`exec_fkaction`, `exec_insertsel`, `exec_copy`, `exec_default`,
`exec_seq`, `exec_seqcrash`, `exec_check`); not the whole suite, at the
user's asking, while another session benchmarks.

### 9.78 array_agg, uuid and bytea

- **`array_agg(x [ORDER BY ...]) [FILTER (WHERE ...)]`,** with DISTINCT.
  - It keeps NULLs as elements (the other aggregates skip them), and gives
    NULL for no rows.
  - Its type is the array of x's type: an array of dates is `date[]`.
  - Its ORDER BY shares `string_agg`'s sort (`orderIdx`).
- **`uuid`** (`Val.Uuid`, OID 2950).
  - It is read in all of PostgreSQL's forms: upper case, braces, no
    hyphens, or a hyphen after any group of four digits.
  - It is shown, compared and keyed as its 36-character lowercase form,
    which sorts as its bytes do, and stored in a row as 16 bytes (tag 12).
  - `gen_random_uuid()` is version 4, from the kernel's random bytes
    (`getrandom`), not `lib/uuid`'s OpenSSL: lexdb links no OpenSSL yet.
- **`bytea`** (`Val.Bytes`, OID 17).
  - It is read in hex (`\x0001ff`, pairs perhaps spaced) or the escape form
    (`\\`, `\nnn`), and shown in hex.
  - `encode` and `decode` take hex, base64 (76 characters a line) and
    escape; with `||`, `length`, and `octet_length` (a text's in bytes).
  - It is compared and keyed as its bytes, and stored with its length (tag
    13).
- **The kinds** join the dates' row tags (`valSize` and `timeVal` read tags 7 to
  13), the row decoder and the batch decoder.

**Tests.** `exec_types`, 40 queries generated from PostgreSQL 18 by
`gen_pg.py types`:
- `array_agg`'s cases;
- uuid's forms and four malformed ones, a uuid key's order and lookups,
  its duplicate, its text;
- gen_random_uuid's version and variant digits, and two calls differing;
- bytea's forms and three malformed ones, encode and decode both ways and
  an unknown format, `||` and the lengths, a bytea key's order and
  lookups.

`gen_pg.py` dropped empty lines from psql's output, so a row of one empty
text vanished. It now drops only the last newline; `exec_time` and
`exec_upsert` came out the same. Run one by one, besides `exec_types`:
`exec_time`, `exec_upsert`, `exec_aggorder`, `exec_agg`, `exec_srf`,
`exec_hashagg`, `exec_any`.

### 9.79 real and double precision

- **The types.**
  - `real` and `float4` are `Val.Real` (OID 700): a double that holds a
    single-precision value.
  - `double precision`, `float8` and `float` are `Val.Float` (OID 701).
  - `float(p)` is a real for p up to 24 and a double precision to 53.
  - Both are kind `K_FLOAT`; arrays are `real[]` and `double precision[]`.
- **Their text** is in `cmd/lexdb_float.lxl`, as PostgreSQL 12 on
  writes it.
  - The value is the shortest decimal that reads back as the value. A real's
    is the fewest digits that read back after rounding to single precision.
  - It is plain for exponents -4 to 14 (5 for a real), else `1.5e-07`; with
    `NaN`, `Infinity`, `-Infinity` and `-0`.
  - Reading accepts spaces, `NaN`, and `[+-]Infinity` or `inf` in any case.
    Out of range is 22003, as are nonzero digits that read as zero.
- **Arithmetic** (`arithFloat`):
  - two reals give a real, rounded to single precision; any other mix with a
    float gives a double precision, as PostgreSQL resolves it;
  - overflow and underflow from finite operands are 22003, a zero divisor is
    22012, and `%` on floats is 42883.
- **Conversions:**
  - to an integer type, rounded half to even (`rint`);
  - to numeric, at 15 significant digits (6 for a real), as
    `float8_numeric`; NaN and the infinities are 0A000 for now, as lexdb's
    numeric has neither;
  - from numeric, by its text.
- **Comparison** treats NaN as equal to itself and after every other value,
  and `-0 = 0`.
  - The key is the bits, turned to sort as the values do, with -0 as 0 and
    every NaN as one.
  - In rows, tag 14 is a double's 8 bytes and tag 15 a real's 4.
- **Functions:**
  - `abs`;
  - `round`, `floor`, `ceil`, `ceiling` and `trunc` (a numeric stays numeric
    and its own; an integer or float gives a double precision);
  - `sqrt`, `cbrt`, `exp`, `ln`, `log10`, `power`/`pow`, `sign` and
    `random()` (from `getrandom`), with PostgreSQL's 2201E and 2201F errors.
- **Aggregates:**
  - `sum` of reals is a real;
  - `avg` and the variances of floats are double precision;
  - `avg` squares its values as `float8_accum` does, so 1e300 overflows as
    in PostgreSQL.
- **`pg_typeof(x)`** is now known: the resolver replaces it with x's type
  (`exprOid`) as text.
- **Binary parameters** of both types are read, and `typLen` gives their
  sizes.

**Tests.** `exec_float`, 48 queries generated from PostgreSQL 18 by
`gen_pg.py float`:
- text both ways and the malformed or out-of-range cases;
- arithmetic and its types (`pg_typeof`), overflow, underflow and division
  by zero;
- casts with integers and numeric;
- comparisons with NaN, -0 and a real against a double;
- the functions and their errors;
- a table of float columns: their order, filters, aggregates and an
  overflowing `avg`;
- a float primary key with NaN, -0 (a duplicate of 0), -Infinity, and
  lookups;
- UPDATE ... RETURNING.

**Two differences, left as they are:**
- **cbrt.** PostgreSQL's `cbrt(27)` is glibc's 3.0000000000000004, and
  Lexell's own `cbrt` gives exactly 3. The test leaves it out.
- **Subnormals.** Lexell's float `toStr` is not shortest for subnormals
  (`1e-310` prints as `9.99999999999997e-311`, though its bits are right),
  so lexdb shows such values with more digits than PostgreSQL. That is for
  the runtime to fix.

Run one by one, besides `exec_float`: `exec_types`, `exec_time`,
`exec_upsert`, `exec_agg`, `exec_aggorder`, `exec_sql`, `exec_retype`,
`exec_window`, `wire_client`, `wire_describe`, `wire_prepared`.

### 9.80 pg_catalog, information_schema, savepoints and VALUES

Stage 3 of 9.75. **What clients send** was captured from PostgreSQL 18 with
`log_statement = all` and from `psql -E`:
- SQLAlchemy's connect, `create_all`, every inspector call Alembic makes
  (columns, keys, foreign keys, indexes, unique and check constraints,
  `has_table`, schemas, views, sequences, comments), and `drop_all`;
- psycopg's;
- psql's `\dt \d \di \dn \ds \dv \l`, and `\d` on a table, an index and a
  sequence.

Those queries are the specification, and they now run against lexdb.

- **The relations** are in `cmd/lexdb_pgcat.lxl`: their columns, and
  PostgreSQL's built-in types (pg_type's rows) with `format_type`.
  - pg_catalog's:
    - `pg_namespace`, `pg_class`, `pg_attribute`, `pg_attrdef`, `pg_type`,
      `pg_index`, `pg_constraint`, `pg_sequence`, `pg_depend`,
      `pg_collation`, `pg_am`, `pg_database`, `pg_roles`, `pg_user`,
      `pg_tablespace`;
    - the views `pg_tables`, `pg_indexes` and `pg_sequences`;
    - with no rows (lexdb has none of the things they describe):
      `pg_description`, `pg_shdescription`, `pg_proc`, `pg_opclass`,
      `pg_inherits`, `pg_policy`, `pg_statistic_ext`, the
      `pg_publication` three, `pg_trigger`, `pg_rewrite`, `pg_enum`,
      `pg_extension`, `pg_foreign_table`, `pg_views`, `pg_matviews` and
      `pg_settings`.
  - information_schema's: `schemata`, `tables`, `columns`,
    `table_constraints`, `key_column_usage`, `referential_constraints`,
    `constraint_column_usage`, `check_constraints`, `sequences`, and
    `views` (no rows).
- **How a relation is read.**
  - The parser makes `pg_class` (bare, or `pg_catalog.pg_class`) and
    `information_schema.tables` a function in FROM, `#pg_class`, as
    `generate_series` is one. A CTE of the same name comes first.
  - `execSrf` makes its rows from lexdb's catalog as the statement's
    transaction sees it (`catSnap`, `catRows`), so DDL earlier in the same
    block shows.
  - Joins, WHERE, subqueries and ORDER BY are the executor's own.
- **OIDs.**
  - lexdb has no OIDs, so they are made from names: a 32-bit FNV hash of
    the kind and the catalog key, from 16384 up (`catOid`). A relation keeps
    its OID while it keeps its name.
  - public is 2200, pg_catalog 11, information_schema 13000; the catalog
    relations clients name as a `classoid` have PostgreSQL's (pg_class
    1259, ...).
  - A primary key is an index of its own here (`t_pkey`), as in PostgreSQL;
    in lexdb it is the table's tree.
- **What the rows say,** as PostgreSQL would:
  - `atttypmod` (varchar's length + 4, numeric's precision and scale);
  - `attidentity`;
  - DEFAULTs as `pg_attrdef` shows them (`nextval('t_id_seq'::regclass)`,
    `'x'::text`, `'-1'::integer`, `now()`), but none for an identity
    column;
  - constraints and their definitions (`PRIMARY KEY (id)`, `FOREIGN KEY
    (a) REFERENCES t(id) ON DELETE CASCADE`, `CHECK ((qty > 0))`);
  - `indkey` as an `int2vector` (`2 3`);
  - `pg_get_indexdef`'s `CREATE UNIQUE INDEX ... USING btree (...) WHERE
    (...)`;
  - `information_schema`'s data types, precisions, identity columns, and
    its sequences, which leave out the identity columns' as PostgreSQL's
    do.
- **New types.**
  - `oid` (an integer, OID 26), `name` (text, 19), `"char"` (text, 18),
    and `int2vector` and `oidvector` (arrays of int2 and oid).
  - The reg types `regclass`, `regtype`, `regnamespace` and `regproc` are
    `Val.Reg`, an OID with the name it shows:
    - compared and keyed as the OID, shown as the name;
    - `'book'::regclass` looks the name up along the path (42P01 if none);
    - `c.oid::regclass` shows a name, qualified if its schema is not on the
      path;
    - `'int4'::regtype` and `to_regtype` use the built-in types.
- **The catalog functions:**
  - `pg_table_is_visible`, `pg_get_constraintdef` (pretty: `CHECK (x)`),
    `pg_get_indexdef` (whole, or a column), `pg_get_expr` (pretty: no outer
    parentheses), `pg_get_serial_sequence`, `pg_get_userbyid`,
    `format_type`;
  - `to_regclass`, `to_regtype`, `to_regnamespace`, `current_schema`,
    `current_user`;
  - `quote_ident`, `array_to_string`, `array_length`, `cardinality`,
    `json_build_object`, `pg_encoding_to_char`;
  - with fixed answers: `obj_description`, `pg_get_triggerdef`, the
    `has_*_privilege`s, `pg_relation_size` and the rest.
  - They read the catalog through a summary the statement binds before it
    runs: one line a fact, in the store's memo under the session. A
    statement whose parse met a catalog relation, a reg type or one of
    these functions carries `CAT_MARK` among its sequence names, and
    `bindSeqs` binds it as it binds nextval's sequences.
  - The session's user, from the startup message, is `current_user` and
    every object's owner.
- **The SQL these queries use:**
  - `pg_catalog.f(...)` and `pg_catalog.type`;
  - `~ !~ ~* !~*` (`lib/regex`), and `OPERATOR(pg_catalog.~)`;
  - `COLLATE name` (read; lexdb compares bytes);
  - subscripts `x[i]`;
  - `ARRAY(subquery)`;
  - set-returning functions in a select list (`unnest`,
    `generate_subscripts`): marked values, made into rows when the query's
    rows are (`expandSrfs`, PostgreSQL 10's zip), and
    `pg_partition_ancestors` in FROM;
  - `current_user`, `session_user`, `user` and `current_schema` without
    parentheses;
  - the settings clients SHOW (`standard_conforming_strings`,
    `server_version_num`, ...).
- **VALUES** (SQLAlchemy's bulk insert reads `FROM (VALUES ...) AS t(a,
  b)`; psql uses `UNION ALL VALUES`).
  - It works in FROM, as a branch of UNION and the rest, and as a
    statement.
  - It is a function in FROM (`#values:k`) whose arguments are the rows'
    values; a column's type is its first typed value's, and the others are
    coerced to it.
- **Savepoints** (psycopg wraps its type lookups in one; Django and
  SQLAlchemy's nested transactions use them). `SAVEPOINT name`, `RELEASE
  [SAVEPOINT] name` and `ROLLBACK [WORK] TO [SAVEPOINT] name`.
  - A savepoint is the block's count of writes (`Txn.mark`). ROLLBACK TO
    drops the writes after it and rebuilds the key index (`Txn.undoTo`),
    keeps the savepoint, and clears the error state.
  - Its reads stay noted: a commit checks them all, the safe side.
  - A tree made after it (a CREATE TABLE) stays, empty.
  - Errors: 25P01 outside a block, 3B001 for an unknown name.

**What the clients do now:**
- **SQLAlchemy 2.1:** every step passes. That covers its connect,
  `create_all`, ORM inserts (`INSERT ... SELECT ... FROM (VALUES ...)`) and
  queries, every inspector call, and `drop_all`.
- **node-postgres:** every step passes.
- **psql:** `\dt`, `\d`, `\di`, `\dn`, `\ds`, `\dv` and `\l`, and `\d` on a
  table, an index or a sequence, show what PostgreSQL's psql shows: columns
  with types, collations, nullability and defaults; indexes with
  predicates; check and foreign-key constraints; "Referenced by"; and a
  sequence's owner.
- **psycopg:** every step that does not use the binary format passes. Its
  binary parameters (bytea, date) and binary results, and asyncpg's
  binary results and COPY, are stage 5; `jsonb` is not done yet.

**Tests.** `exec_catalog`, 66 statements generated from PostgreSQL 18 by
`gen_pg.py catalog`, all the same:
- a schema of two schemas: serial and identity keys, varchar(n),
  numeric(p, s), a text array, defaults (a negative one among them),
  CHECKs, a foreign key with actions, a partial unique index;
- everything above that holds no OIDs: the information_schema relations;
  pg_class, pg_attribute, pg_attrdef, pg_constraint (with
  `pg_get_constraintdef`), pg_index (`indkey`, `pg_get_indexdef`,
  `pg_get_expr`), pg_indexes, pg_tables, pg_namespace, pg_sequence and
  pg_type;
- the reg types and their errors, `to_regclass` and `to_regtype`,
  `pg_get_serial_sequence` and `format_type`;
- visibility under `SET search_path`, `current_schema`;
- `~` and its kin, subscripts, `pg_catalog.`-qualified names;
- VALUES three ways, select-list unnest zipped and crossed;
- the array functions, `json_build_object`, `ARRAY(subquery)`;
- savepoints: an error rolled back to, one released, and their errors.

`gen_pg.py` writes a statement's tag after its RETURNING rows, but not
SHOW's: psql shows none.

**Differences from PostgreSQL, left as they are:**
- the defaults and CHECKs of a numeric column keep the constant as written
  (`0`, where PostgreSQL writes `0::numeric` in a CHECK);
- `generate_subscripts` of an `int2vector` counts from 1 (PostgreSQL's
  vectors count from 0);
- not-null constraints are not rows of `pg_constraint` (PostgreSQL 18
  makes them some);
- `current_database()` is `lexdb` whatever database the client named.

### 9.81 Authentication and TLS

Stage 4 of 9.75. Until now lexdb let any connection in as any user, in
plaintext: fit for loopback only.

- **Roles** are rows of the catalog (`\x05name`): whether one may log in,
  whether it is a superuser, and its password's SCRAM verifier. The
  verifier is PostgreSQL's form, `SCRAM-SHA-256$4096:salt$StoredKey:ServerKey`;
  the password itself is never kept.
  - The statements:
    - `CREATE ROLE | USER name [WITH] options`, where USER implies LOGIN;
    - `ALTER ROLE | USER name [WITH] options`, `ALTER ROLE name RENAME TO
      new`;
    - `DROP ROLE | USER [IF EXISTS] name, ...`.
  - Their options are LOGIN, SUPERUSER and their NOs, and `[ENCRYPTED]
    PASSWORD 'text' | NULL`. The other options PostgreSQL has are read and
    not kept.
  - A PASSWORD that is already a SCRAM verifier is kept as given (pg_dump
    writes them). An MD5 one is refused (0A000), and an empty one is none.
  - **Who may:** a superuser role, or a session that is no role (one that
    came in by trust). A role may change its own password (42501
    otherwise).
  - **Errors** as PostgreSQL's: 42710 exists, 42704 does not exist, 55006
    dropping yourself, 42939 for a `pg_` name.
  - `pg_roles` and `pg_user` list the roles (and the trusted session's user
    when it is none). Roles replicate with the catalog, and a replica
    refuses role DDL as it refuses any write.
- **Methods**, by the connection's kind: `--auth` for TCP, `--auth-local`
  for the Unix socket. Each is `trust` (the default, as initdb's) or
  `scram-sha-256`.
  - **trust** lets any user name in, as before.
  - **SCRAM-SHA-256** (`cmd/lexdb_auth.lxl`, RFC 5802 and 7677) checks the
    role's verifier.
    - The server offers `SCRAM-SHA-256-PLUS` too over TLS, binding the
      exchange to the connection (tls-server-end-point: a hash of the
      server's certificate, `tls.Engine.ownEndPoint`, new in lib/tls). A
      client that can bind but says it cannot ("y") is refused, as a
      downgrade.
    - An unknown role, or one with no password, goes through the same
      exchange with a made-up verifier and fails at its end (28P01, the
      same message), so a client cannot tell which roles exist.
    - A role that may not log in is refused after the exchange (28000).
    - With no roles yet, nobody gets in by SCRAM. The first roles are made
      over the trusted Unix socket, as PostgreSQL's are made by peer
      authentication.
- **TLS:** `--tls-cert FILE [--tls-key FILE]`.
  - An SSLRequest is answered `S`, and the handshake is lib/tls's memory
    engine. `Wire.fill` and `Wire.flush` read and write through it, so
    every message, COPY included, goes over TLS.
  - Bytes the client sent after the SSLRequest, before TLS, are refused
    (CVE-2021-23214).
  - Each accept loop loads the certificate once, and every connection
    shares that context.
  - `--require-tls` refuses a TCP connection without TLS (28000).
  - GSSAPI encryption is answered `N`. Direct TLS (PostgreSQL 17's
    `sslnegotiation=direct`) is not done.
- **The settings** are checked when the server starts: a method it does not
  know, or a certificate it cannot load, stops it with a message. They are
  then kept in the store's memo (`lexdb_wire.configure`), where the accept
  loops read them, so the tests' accept loops did not change. The master,
  the replicas and the supervisor all take the same flags.
- `current_user` is the authenticated role.
- `repeat(text, n)`, which the test wanted, was missing; it is added.

**Clients, against a server with `--auth scram-sha-256` and TLS:**
- **psql (libpq 18):** connects with `sslmode=verify-full`,
  `channel_binding=require` and TLS 1.3. Wrong passwords, unknown roles and
  NOLOGIN roles get PostgreSQL's messages. 5 MB of SELECT and COPY go
  through TLS both ways.
- **psycopg** (channel binding required) and **node-postgres** (TLS
  verified against the CA) connect and query.
- **asyncpg** connects and authenticates over TLS. It then stops at binary
  results (stage 5).

**Tests.** `wire_auth`, against Lexell's own client (lib/postgres over
pgwire). The certificates are made at test time by lib's test PKI
(`tlstest.pki()`, the openssl command; skipped without it). It covers:
- roles made over trust, and `pg_roles` and `pg_user`;
- SCRAM without TLS: the right password, a wrong one, an unknown role, a
  NOLOGIN role;
- SCRAM-SHA-256-PLUS with `verify-full` against the test CA, and a 1 MB
  result over TLS;
- a role changing its own password and refused CREATE ROLE, a superuser's
  ALTER and DROP, and the errors;
- `--require-tls` both ways.

**Not done:**
- per-database or per-address rules (pg_hba.conf);
- `password` (cleartext), `md5`, client certificates (`cert`), GSSAPI;
- SASLprep of passwords: they are used as their UTF-8 bytes, which is
  SASLprep's answer for ASCII;
- the role's own settings (`ALTER ROLE ... SET`) and memberships (`GRANT
  role`);
- privileges on tables. Any role that logs in may read and write
  everything, as a superuser may in PostgreSQL.

### 9.82 Views

Stage 5 of 9.75 as reordered: views before privileges, because a view is
how PostgreSQL gives a role some columns or rows of a table.

- **`CREATE [OR REPLACE] VIEW name [(column, ...)] AS query`.**
  - The query may be a SELECT, `WITH ... SELECT`, or VALUES. It is checked
    by planning it, which gives the view's columns.
  - A view shares a table's names (a catalog row under its name), so the
    two cannot have the same one (42P07).
  - More column names than columns is 42601, and the same name twice is
    42701.
  - A view that reads itself is refused (42P17), and so is a chain of views
    more than 64 deep.
  - **OR REPLACE** keeps PostgreSQL's rules. The old columns stay, in order,
    with their names and types (42P16 otherwise); new ones may follow. On a
    table it is 42809.
  - `WITH CHECK OPTION` and view options are refused (0A000). A parameter is
    42P02.
- **What is kept:** the query's text, cut from the statement by its tokens'
  positions; the columns' names, types and typmods; and the catalog keys of
  the relations the query reads (`readsOf`: FROM items, subqueries, CTEs,
  set operations). The row starts with `VIEW_MARK`, four `0xFF` bytes, where
  a table's starts with its tree's number.
- **Where a view is named in FROM,** `buildQuery` finds it where it finds a
  table, parses its text, and plans it as a subquery in FROM (`planSub`,
  not seeing the query around it).
  - The plan goes after the statement's own subqueries in `Query.subs`, and
    its level reads its rows as a FROM subquery's.
  - So a view costs a statement nothing until it is used. Kept plans hold
    the view's plan, and DDL bumps the catalog's version.
  - Views of views plan the same way. Column aliases (`v AS x(a, b)`)
    rename the view's columns.
  - Column aliases on a table are now allowed too: lexdb refused them
    before, and PostgreSQL does not.
- **Dependencies,** found through the views' kept keys:
  - `DROP TABLE` of a table a view reads is refused (2BP01) unless CASCADE,
    which drops the views too, and the views on them;
  - `DROP VIEW [IF EXISTS] name, ... [CASCADE]` works the same way;
  - `DROP SCHEMA ... CASCADE` drops its views, and the views elsewhere that
    read its tables;
  - DROP VIEW on a table, DROP TABLE on a view, and ALTER TABLE on a view
    are 42809.
- **Where lexdb differs from PostgreSQL** (deliberately, for now;
  `exec_viewsx` holds its own answers):
  - **Views are read-only.** INSERT, UPDATE and DELETE on a view are
    refused (0A000). PostgreSQL updates a simple view's table.
  - **A view keeps its text, not a tree of OIDs.** So renaming a table it
    reads, or renaming, dropping or retyping a column of one, or moving it
    to another schema, is refused (2BP01, saying to drop the view and make
    it again). PostgreSQL follows a rename. Adding a column is allowed.
  - `ALTER VIEW name RENAME TO new` works while no other view reads it.
  - `pg_get_viewdef`, `pg_views.definition` and
    `information_schema.views.view_definition` give the text as written,
    with a `;`. PostgreSQL gives its own formatting.
  - A view's columns keep their types but not a table column's typmod
    (`numeric`, not `numeric(10,2)`).
- **The catalog:**
  - `pg_class` (relkind `v`), `pg_attribute`, `pg_views`, and
    information_schema's `tables` (`VIEW`), `columns` and `views`;
  - `'v'::regclass`, and `pg_get_viewdef` by OID or name.
  - psql's `\dv`, `\d v` and `\d+ v` show views as PostgreSQL's psql does,
    the definition included. SQLAlchemy's `get_view_names` and
    `get_view_definition` work.
- **For psql's `\d+` on a view,** two things were added: SQL's `trim([LEADING
  | TRAILING | BOTH] [chars] FROM x)`, with `btrim`, `ltrim` and `rtrim`
  taking the characters to remove; and `pg_get_ruledef` (NULL: lexdb has no
  rules).

**Tests.**
- `exec_views`: 56 statements generated from PostgreSQL 18, all the same.
  They cover:
  - views over a filter, a join, a grouped join, a CTE and VALUES; a column
    list; a view of a view; one in another schema;
  - reads with WHERE, joins to tables, IN, scalar subqueries and column
    aliases, on views and tables;
  - OR REPLACE's three errors and its added column;
  - the name clashes, the catalog's rows;
  - DROP's dependencies and CASCADE, IF EXISTS, a schema's CASCADE;
  - the `trim` forms.
- `exec_viewsx`, by hand: lexdb's own answers above (writes refused, renames
  and column changes refused, ALTER VIEW, the text kept, a view reading
  itself).

### 9.83 Privileges

Stage 6 of 9.75: owners, GRANT and REVOKE, roles' memberships, and SET
ROLE, as PostgreSQL has them. Until now any role that logged in could read
and write everything.

- **Who is checked:** the session's current role. That is SET ROLE's role,
  else SET SESSION AUTHORIZATION's, else the login's.
  - A superuser role is not checked.
  - Neither is a session whose user is no role: one that came in by trust,
    as every session did before 9.81. So existing deployments and the
    tests run as before.
- **What is kept:** catalog rows of their own, so tables' rows did not
  change.
  - `ACL_PRE` and an object hold its owner and its grants. The object is
    `r:` and a relation's catalog key (a table, view or sequence), or `n:`
    and a schema.
  - Privileges are PostgreSQL's aclitem letters: `r` SELECT, `a` INSERT,
    `w` UPDATE, `d` DELETE, `D` TRUNCATE, `x` REFERENCES, `t` TRIGGER, `U`
    USAGE, `C` CREATE.
  - `MEM_PRE`, a role and a member, holds a membership. A role acts as
    itself, every role it is a member of (followed up the chain), and
    PUBLIC.
- **Owners.** CREATE TABLE, VIEW and SEQUENCE make the current role the
  owner, and a table's serial and identity sequences go to the table's
  owner. CREATE SCHEMA gives the schema to AUTHORIZATION's role, or to its
  maker.
  - Objects made before this have no owner: only superusers (and trusted
    sessions) may do an owner's things with them.
  - The schema public has PostgreSQL 15's grants: USAGE for PUBLIC, no
    CREATE.
- **The checks,** with PostgreSQL's 42501 messages:
  - **Reading:** SELECT on each table and view a query reads (`scCheck` in
    `buildQuery`), and USAGE on its schema.
    - A view's own relations are read as the view's owner, so a view gives
      a role exactly what it shows.
    - The checks happen when a query is planned. A prepared statement's
      kept plan is keyed by the catalog's version, which every GRANT,
      REVOKE, role DDL and OWNER TO bumps, and by SET ROLE's role.
  - **Writing** (`dmlCheck`):
    - INSERT, UPDATE and DELETE need their privilege on the target;
    - SELECT too where the statement reads rows: a WHERE, RETURNING, a SET
      that reads a column, ON CONFLICT DO UPDATE (which needs UPDATE as
      well);
    - COPY FROM needs INSERT, and COPY TO is a query.
  - **Sequences:** nextval and setval need USAGE or UPDATE, currval USAGE
    or SELECT, checked when the statement binds the sequences it names.
  - **DDL:** CREATE TABLE, VIEW and SEQUENCE need CREATE on the schema.
    ALTER, DROP, CREATE INDEX, RENAME and OR REPLACE need the owner. CREATE
    SCHEMA needs a superuser (PostgreSQL: the database's CREATE). DROP
    SCHEMA needs the schema's owner.
- **The statements:**
  - `GRANT privileges | ALL ON [TABLE] t, ... | SEQUENCE s, ... | SCHEMA s,
    ... | ALL TABLES IN SCHEMA s | ALL SEQUENCES IN SCHEMA s TO role |
    PUBLIC | CURRENT_USER, ...`, and REVOKE ... FROM. The grant is the
    owner's to give. A privilege that does not fit the object is 0LP01, an
    unknown role 42704. ALL TABLES IN SCHEMA means the tables and views
    there now.
  - `GRANT role TO role` and REVOKE: a superuser's to give, with cycles
    refused (0LP01).
  - `ALTER TABLE | VIEW | SEQUENCE | SCHEMA name OWNER TO role`: a
    superuser's, or the owner's when it is a member of the new owner.
  - `CREATE SCHEMA [name] AUTHORIZATION role`.
  - `GRANT ... ON DATABASE` is accepted with no effect: lexdb has no
    database privileges, so everyone may connect.
  - `SET [SESSION] ROLE name | NONE`, `RESET ROLE`: the session's user
    must be a member of the role, or a superuser.
  - `SET SESSION AUTHORIZATION name | DEFAULT`, `RESET SESSION
    AUTHORIZATION`: for a superuser's login only. Both are restored by a
    block's ROLLBACK, as `search_path` is.
  - `current_user` is the current role, and `session_user` the session's
    user.
- **Keeping grants with their objects.**
  - A dropped object's grants go with it, so a new table of the same name
    gets none of them.
  - A rename, SET SCHEMA, a schema's rename and a role's rename carry the
    owner and grants along.
  - DROP ROLE is refused while the role owns something (2BP01). Its grants
    and memberships go with it, where PostgreSQL asks for them to be
    revoked first.
  - Renaming a schema that holds a view, or that holds a table a view
    reads, is refused, as a view keeps names as text (9.82). This also
    stops 9.82's schema rename from treating a view's row as a table's.
- **The catalog:**
  - `pg_class.relowner` and `relacl` (PostgreSQL 16's aclitem text:
    `boot=arwdDxt/boot,team=ar/boot`), and `pg_namespace.nspowner` and
    `nspacl`;
  - `pg_roles` with each role's OID, and `pg_auth_members`;
  - `pg_tables.tableowner` and `pg_views.viewowner`,
    `information_schema.table_privileges`, and `pg_get_userbyid`;
  - `has_table_privilege`, `has_schema_privilege`,
    `has_sequence_privilege` and `has_any_column_privilege`, with or
    without a role, by name or OID, true if any privilege named is held.
    They read the bound catalog, roles and grants included.
  - psql's `\dp`, `\du` and `\dn+` show what PostgreSQL's psql shows.

**Tests.**
- `exec_privs`: 106 statements generated from PostgreSQL 18, all the same.
  A superuser acts as roles through SET ROLE, and the test covers:
  - each DML statement, and when each needs SELECT as well;
  - schema USAGE and CREATE, ALL TABLES IN SCHEMA;
  - a view read as its owner; membership given and taken;
  - owners: a role's own table, view and index; OWNER TO; who may not ALTER
    or DROP;
  - a sequence's USAGE; the catalog functions and views;
  - the errors, and DROP ROLE's dependency.
- `exec_privsx`, by hand: lexdb's own answers. These are SET ROLE undone
  by ROLLBACK, SET SESSION AUTHORIZATION, grants following renames, a new
  table of an old name with none, a view of a view read as each owner, and
  DROP ROLE.
- `wire_auth`: a role that logs in by SCRAM is refused, then granted
  SELECT but not UPDATE. A prepared statement made as a superuser is
  refused after SET ROLE, and works again after RESET ROLE.

**Not done:**
- column privileges (`GRANT SELECT (a) ON t`), grant options (`WITH GRANT
  OPTION`), and `WITH ADMIN OPTION` and membership options;
- `ALTER DEFAULT PRIVILEGES`, `REASSIGN OWNED`, `DROP OWNED`;
- `CREATEROLE` and `CREATEDB` as their own attributes: a superuser does
  their work;
- row security (policies);
- the USAGE a serial column's sequence needs for an INSERT (PostgreSQL asks
  for it);
- REFERENCES, checked when a foreign key is made;
- privileges on functions and types.

### 9.84 COPY: lines sent as they are made; what a bulk load keeps

The user's request: COPY's speed and memory, before migrations and row
locking. Measured with psql's `\copy` of 1M rows of three columns (26 MB:
`id int primary key, n int, s text`), on a fresh data directory, the
server's peak RSS from `/proc`:

| | before | after | PostgreSQL 18 |
|---|---|---|---|
| `\copy from` | 1.55 s, 512 MB | 1.07 s, 339 MB | 0.57-0.87 s |
| `\copy to` | 0.76 s, 813 MB | 0.41 s, 57 MB | 0.11 s |

**COPY TO is sent as it runs.** Before, the query's rows were made whole,
then a second copy of them as lines, then sent.
- `Session.runOut` runs a COPY TO with `out`, a closure the wire gives:
  `out(n, b)` gets `b`, CopyData messages for a query of n columns, about
  64 kB at a time. The executor frames the messages, a line each, as
  PostgreSQL sends them (psycopg reads a row per message). The wire sends
  CopyOutResponse before the first part and CopyDone after the last.
- A closure cannot be stored (SPEC 4.6), so `out` is a parameter from
  `runIn` down to `copyStmt`. The wire's closure uses its connection while
  the session runs: the session is moved out of the Wire for the run
  (`parkedSession` holds its place).
- `eachRow` gives a planned SELECT's rows to a callback. A plain query
  (no sort, grouping, DISTINCT, window, set operation, OFFSET or
  set-returning function in its list) gives each row as the scan reads it,
  so nothing is kept. Any other query is made whole first, as before; only
  the copy as lines is saved.
- An error after lines went out is an ErrorResponse with no CopyDone, as
  in PostgreSQL. A snapshot too old (72000) is not retried once lines have
  been sent.
- A value with nothing to escape is added whole. Before, every byte was
  looked at and added one at a time.
- `Wire.flush` writes its buffer's bytes (`StrBuf.view`, new). Before, it
  copied them twice (`toStr`, then `writeStr`). This holds for every
  result, not only COPY's.

The 57 MB left is the table's pages read into the cache. The time left is
the scan's per-row cost (decoding, `eval`, `text` per value), which every
query pays.

**COPY FROM: where the memory went**, measured at each step:

| step | RSS before | RSS after |
|---|---|---|
| input held | 34 MB (61 MB peak while it came) | the same |
| rows written, before the commit | 290 MB | 211 MB |
| peak during the commit | 473 MB | 347 MB |
| left after it | 202 MB | 171 MB |

Four changes:
- **A transaction's writes are indexed per tree, by their own key**
  (`Txn.idxTrees`, `Txn.idx`). Before, there was one map keyed by a new
  string `"tree:key"` per write.
- **Reads of keys in order, with no key of the tree between them, are one
  range.**
  - An insert reads its key first (the unique check), and each read was a
    mark with a string of its own: 1M marks for 1M rows.
  - Now a read just after the last one widens it, when the leaf shows no
    key between them, or the tree is empty. The leaf's key before the new
    one is checked; at a leaf's start nothing is looked for.
  - A load in key order is then a few marks.
  - The range is wider than what was read: a commit into the gap between
    two loaded keys now conflicts. That is the safe side, and a load's own
    keys fill the gap anyway.
- **A commit of more than 1024 writes to a tree logs their range**
  (`WEntry.hi`), not each key, for the checks of transactions still
  running. Before, a 1M-row commit added 1M entries to `Db.wlog`, and half
  of them stayed there afterwards.
- **A commit's log records go into room made for them once**
  (`reserveBatch`), and the batch starts with room for its frame's header.
  `frame` fills in the header and padding in place. Before, the batch grew
  by doubling, holding the old and new arrays at once, and `frame` copied
  it whole.

What is left grows with the rows: about 176 bytes a row for the
transaction's writes until it commits, and about 130 a row for the tree's
nodes in the cache after. A transaction's writes stay in memory until its
commit (4.4), and a COPY is one statement, so it is all or nothing. Loading
10M rows would hold about 1.8 GB until the commit. Bounding that would need
one of:
- a COPY committed in parts, an option rather than the default, since
  PostgreSQL's COPY is all or nothing;
- a transaction's writes spilled to disk past a size, as PostgreSQL's
  sorts spill.

Neither is built.

**COPY FROM: where the time went.** 1M rows, timed in the server: the
input took 25 ms, the rows 930 ms, the commit 410 ms. Fixed:
- **A field with no escape is a slice of the input,** not a copy made a
  byte at a time.
- **The error's CONTEXT** (`COPY t, line n`) is made only on an error, not
  for every row.
- **Each value is turned to its column's type once,** by `insertOne`.
  Before, COPY's loop did it first so that an error could name the column;
  now, on an error, the values are checked again to find which.
- **A put no longer looks for an old large value to drop** (`dropChunks`)
  when the table has no companion tree, so none can exist. It was a
  descent of the tree per row in the commit: 31% of the commit's time.
- **The commit checks that a tree still exists** once per run of writes to
  it, not once per write.

After: the rows take 740 ms and the commit 310 ms. What is left:
- the executor's per-row cost (`insertOne`, encoding the row, two map
  lookups);
- two descents of the tree per row: the unique check, and the commit's
  put;
- a third in the commit's `writeNeeds`, which makes sure every leaf a
  write needs is in the cache before it starts.

A load in key order could reuse the last leaf rather than descending again
each time; that is not done.

**Tests:**
- `wire_copy`, nine new lines, from a raw client:
  - 5000 rows in parts, each CopyData one line;
  - a sorted query (made whole first);
  - CSV with a header, and LIMIT;
  - an error after some parts went out: ErrorResponse, no CopyDone;
  - the extended protocol's COPY TO.
- `store_bulk` (new):
  - reads widened across a gap, and the gap's conflicts;
  - reads with a key between them kept apart;
  - an empty tree;
  - a 2000-write commit logged as a range (a key inside it, written or
    not, conflicts; one outside does not), and a 100-write one logged key
    by key;
  - one transaction's own writes to two trees, with the same key in each.

The suite passes (76). The benchmark scripts are in the session's scratch
folder.

### 9.85 What migration tools need

The user's next items, after COPY (9.84): first what migration tools need,
then row locking (9.86). Probed the way 9.75 did: two tools pointed at a
new lexdb.
- **Alembic 1.20** ran four revisions. They:
  - made tables with foreign keys, identity and defaults;
  - added constraints after the fact;
  - changed a column's type, NOT NULL and default, and renamed a column and
    a table;
  - made an expression index, a partial index, an enum and a JSON column.

  It then went down to base and up again.
- **Django 6.1** ran `migrate`: its own apps (auth, contenttypes, sessions,
  admin) and a shop app with foreign keys, a many-to-many through a model,
  unique_together and an index. Then its ORM ran select_for_update,
  get_or_create, update_or_create, bulk upserts, aggregates over joins,
  PROTECT and CASCADE deletes, and its introspection.

**What already worked:** ADD CONSTRAINT (FOREIGN KEY, UNIQUE, CHECK), ALTER
COLUMN TYPE, SET and DROP NOT NULL, SET DEFAULT, renames of columns and
tables, partial indexes. Alembic's first three revisions ran, and went down
and up again.

**What failed, and is now built:**
- **DEFERRABLE foreign keys.** Django makes every foreign key DEFERRABLE
  INITIALLY DEFERRED, and adds a column's with SET CONSTRAINTS ...
  IMMEDIATE after it.
  - A foreign key keeps DEFERRABLE and INITIALLY DEFERRED. In its catalog
    row they are in high bits of the byte that holds ON UPDATE, so a row
    written before reads as neither.
  - In a transaction block, a deferred key's checks are not done at the
    statement's end (9.41). They wait in `Txn.pending` until COMMIT, or
    until SET CONSTRAINTS ... IMMEDIATE names the key.
  - A check is done again from the key alone: it fails if the key is still
    missing from the parent and some row still references it. So a row
    deleted since, or written and then undone by ROLLBACK TO, leaves
    nothing to fail.
  - A failing COMMIT rolls back, as in PostgreSQL. Outside a block, a
    statement is its own transaction: its end is its commit.
  - RESTRICT is never deferred.
- **SET CONSTRAINTS ALL | names DEFERRED | IMMEDIATE.** It used to be
  accepted and ignored.
  - It now sets the mode for the transaction (`Txn.consAll`,
    `consNames`).
  - A name that is not a deferrable foreign key is 42809, and an unknown
    one 42704.
  - Outside a block it does nothing, as PostgreSQL does after its warning.
  - `pg_constraint.condeferrable`, `condeferred`, `pg_get_constraintdef`
    and `information_schema.table_constraints` show the flags.
- **An index column's options** (`varchar_pattern_ops`, DESC, NULLS
  FIRST/LAST, COLLATE). Django makes a `_like` index with the pattern
  operator class for every indexed varchar.
  - They change nothing. lexdb's text compares bytewise, which is what the
    pattern classes give PostgreSQL, and a B+tree is read either way.
  - They are kept (`Index.opts`, flag 8 in the catalog row) for
    `pg_get_indexdef` and `pg_index.indoption`, which Django's
    introspection reads.
  - An operator class not among PostgreSQL's B-tree ones is 42704.
- **CREATE INDEX CONCURRENTLY and DROP INDEX CONCURRENTLY.** They are
  accepted, and inside a block they are 25001, as in PostgreSQL. lexdb's
  build is one transaction either way.
- **ADD COLUMN with constraints.** `ADD COLUMN x int REFERENCES t`,
  `UNIQUE` and `CHECK` become the column's ADD then an ADD CONSTRAINT each.
  IF NOT EXISTS on a column already there adds neither.
- **The bitwise operators** `& | # << >>` and prefix `~`, at PostgreSQL's
  "other operator" precedence. Django's introspection uses `(option & 1)`.
- **`key` is no longer reserved.** It isn't in PostgreSQL, and Django's
  introspection names a column `key`. `for` is reserved now, as it is
  there: `FROM t FOR UPDATE` took it as t's alias.
- **A CHECK constraint's conkey** lists the columns it uses. Django finds a
  field's checks by their columns when it alters the field.

**Not built, found by the probe:**
- **Indexes on expressions** (`CREATE UNIQUE INDEX ON t (lower(email))`),
  which Alembic and Django's functional indexes write. They are refused
  with a clear 0A000. They need an index entry made from an expression, and
  the planner matching the expression where it is used.
- **CREATE TYPE ... AS ENUM**, which SQLAlchemy's Enum writes on
  PostgreSQL.
- JSON (the user's decision: not yet).

After these, Django's `migrate` runs whole and all of its ORM probe passes.
Alembic's revisions run apart from the expression index and the enum.

**Tests:**
- `exec_migrate`: 105 statements generated from PostgreSQL 18 by
  `gen_pg.py migrate`, all the same. They cover:
  - deferred keys at COMMIT, a failing COMMIT, SET CONSTRAINTS each way and
    its errors;
  - the catalog's flags;
  - ADD COLUMN with constraints;
  - index options as `pg_indexes` shows them, and `indoption`;
  - CONCURRENTLY in and out of a block;
  - the operators, `key` as a column;
  - in one session, the locking clauses, their errors and the advisory
    functions (9.86).
- `exec_fkey`'s refused DEFERRABLE became NOT DEFERRABLE INITIALLY
  DEFERRED's 42601.

### 9.86 Row locks and advisory locks

**Why lexdb needs them.** lexdb's read-write transactions are optimistic
and serializable (4.4): one that read a row another then changed fails at
its COMMIT (40001). That keeps data right, but applications written for
PostgreSQL do not retry:
- Django's `select_for_update()` (in `update_or_create`, too), Rails'
  `lock`, and SQLAlchemy's `with_for_update()` expect the second
  transaction to wait for the first, then go on with what it committed.
- Job queues (good_job, Oban, river, pg-boss) take work with `FOR UPDATE
  SKIP LOCKED`, and expect two workers never to get the same row, or to
  fail.
- Migration runners (Rails, Prisma, Flyway) take `pg_advisory_lock` so
  that two deploys do not migrate at once.

**The lock table** (`lexdb_store`: `Db.locks`, `lockAs`, `lockRow`,
`unlockAll`).
- Locks are kept in the store, not in the rows. A lock key is "tree:key"
  for a row, or "adv:" and the numbers for an advisory lock. Its holders
  are owner ids with their modes.
- The modes are PostgreSQL's four, with its table of which conflict: FOR
  KEY SHARE, FOR SHARE, FOR NO KEY UPDATE, FOR UPDATE. An owner holds a key
  once, in its strongest mode.
- An owner is a transaction (`Txn.lockId`, given at its first lock; its
  keys in `Txn.held`), or a session for advisory locks (minus its id).
- Commit and abort release a transaction's locks. Commit releases them
  after the commit is applied, so those it wakes read what it wrote. The
  session's close aborts its block, so a dropped connection's locks go
  too.
- A transaction a lock keeps out waits on a promise, woken when a holder
  releases the key, and tries again.
- Before it waits, `Db.waitFor` (owner to the key it waits for) is followed
  from the holders. A wait that would close a cycle is 40P01.

**SELECT ... FOR UPDATE | NO KEY UPDATE | SHARE | KEY SHARE [OF t] [NOWAIT
| SKIP LOCKED]:**
- **Rows are locked in the output's order, as PostgreSQL's LockRows below
  its Limit.**
  - Locking the rows as the scan chose them was tried first. It locked
    every row the WHERE passed, before ORDER BY and LIMIT, so a job
    queue's first worker locked every waiting job and the second found
    none.
  - Now each locked table's key columns are read as extra outputs after
    the query's own (`Sel.locks`, `nOut`). The query runs without its LIMIT
    and OFFSET (`Run.noLimit`), and `runLocking` locks the rows in order.
  - A row SKIP LOCKED leaves out does not count towards the LIMIT. A row
    that OFFSET passes over is locked too, as in PostgreSQL.
  - The cost is that the query makes all its rows before the first lock: a
    LIMIT does not stop the scan early.
- **A lock waited for means the rows may have changed**, so the query runs
  again holding the locks it has. It then reads what the other committed,
  where PostgreSQL re-checks the row. It reads the latest commit, not the
  block's snapshot, as UPDATE does (9.16). Outside a block it runs on a
  live transaction, not a snapshot.
- **Its reads are not noted for COMMIT's check** (`Txn.quiet`): the locks
  keep the rows it gives. Noted, they made the waiter of a lock fail at
  its COMMIT, and a SKIP LOCKED worker fail when another committed the job
  it skipped. That is PostgreSQL's READ COMMITTED for this statement; the
  block's other statements stay serializable.
- **Errors, as PostgreSQL's:**
  - with aggregates, GROUP BY, HAVING, DISTINCT, windows or a set
    operation: 0A000;
  - the nullable side of an outer join: 0A000;
  - OF a table not in FROM: 42P01;
  - NOWAIT on a held row: 55P03;
  - in a READ ONLY block, or on a replica: 25006.

**UPDATE and DELETE** take the row's lock before they write it: FOR UPDATE
for a DELETE or a key change, FOR NO KEY UPDATE otherwise.
- In a block they keep it to the end, so a FOR UPDATE in another session
  waits for the block.
- Outside one they only wait for others' locks and take none: their commit
  follows at once. A table-wide UPDATE does not fill the lock table, and
  with no locks anywhere it costs one check.
- A lock waited for runs the statement's search again, with the first
  try's reads forgotten (`Txn.forgetReads`).
- INSERT ... ON CONFLICT DO UPDATE does not lock the row it updates yet.

**Advisory locks** (`pg_advisory_lock`, `_shared`, `pg_try_*`, `*_xact_*`,
`pg_advisory_unlock`, `_shared`, `_all`; one bigint, or two ints, which
are keys apart from one bigint's):
- They use the same table, owned by the session.
- The session counts its holds in the store memo, so they are re-entrant;
  the table's lock goes with the last hold.
- A transaction's are released when no block is open after a statement,
  and all of them when the session closes.
- Unlocking one not held gives false. A NULL key gives NULL.

**Tests:**
- `exec_locks` (new): sessions in tasks of their own.
  - A waiter reads the holder's commit: 105, then 115, with no 40001.
  - Six sessions × ten increments by FOR UPDATE: 60, none failing.
  - Four SKIP LOCKED workers do twenty jobs, each once, none failing.
  - NOWAIT; a block's UPDATE holding its row; an UPDATE outside a block
    waiting.
  - A deadlock: 40P01, and the other then gets its row.
  - Locks gone with ROLLBACK and with the session's close.
  - Advisory locks between sessions; none left at the end.
- `exec_migrate` (9.85): the clauses and functions in one session.
- `exec_snapshot`: its two blocks writing one row would now wait for each
  other, in one task. It is now write skew: both read a row, one writes it
  and the other another, and the second COMMIT is still 40001.

Checked by hand with Python's psycopg against a server: the same
scenarios, and Django's select_for_update, skip_locked, nowait and of. The
suite passes (78).

**Not done:**
- statement_timeout does not end a wait for a lock, and there is no
  lock_timeout;
- `pg_locks` is not shown;
- ROLLBACK TO keeps the locks taken after the savepoint (PostgreSQL drops
  them);
- a view in FROM is not locked through.

### 9.87 COPY FROM read as it comes; batch_rows

COPY TO was sent as it ran (9.84), but COPY FROM still was not. The wire
collected the client's CopyData until CopyDone (26 MB of input held as
34 MB, 61 MB while it came), then the statement read it. A 10 GB file
needed more than 10 GB of memory.

**Read as it comes.**
- `Session.copyInFrom` takes `pull`, a closure the wire gives (threaded
  like 9.84's `out`). Each call returns a `CopyPart`: the CopyData already
  received, up to about 64 kB. The last part comes with CopyDone, or
  carries CopyFail's message, or a protocol error.
- `copyStmt` keeps what is not yet read in `buf`. A record that runs off
  its end waits for the next part, and parsing starts again at the
  record's start with the part added. That covers a text record with no
  newline yet, and a CSV quote not yet closed (CSV's only parse error).
  An end marker split across parts waits the same way.
- `Session.copyIn(data)` gives its data as one part, so `exec_copy` runs
  the same code.
- An error part way is sent at once, as in PostgreSQL. The CopyData,
  CopyDone and CopyFail that follow are dropped by the wire's `step`, as
  PostgreSQL drops them. A CopyFail after rows that were read rolls them
  back.
- **The cost:** a COPY whose data was read as it came is not run again on
  a conflict at its commit (40001), because the data is gone. Its reads
  are few since 9.84 (its keys are one range), so conflicts are rare.
- **The behaviour change:** a bad line is reported when it arrives, before
  a CopyFail that comes after it, as PostgreSQL reports it. `wire_copy`'s
  CopyFail case now sends a valid line first.

**WITH (batch_rows n), lexdb's own.** The user's choice of how to bound a
large load (instead of spilling a transaction's writes to disk):
- COPY FROM commits each n rows: the batch's foreign keys checked, then its
  commit, then a new transaction (the same path, session and now()) for
  the rest.
- It is not all or nothing: a failure keeps the batches before it. Its
  error's context says how many rows were committed.
- Inside a transaction block it is 25001, since the block commits once.
  For COPY TO it is 0A000. n must be positive (22023). It is never run
  again on a conflict.

**Measured** with 1M rows (26 MB) through psql's `\copy`:

| | before | read as it comes | with batch_rows 100000 |
|---|---|---|---|
| load | 1.07 s, 339 MB | 1.16 s, 314 MB | 1.48 s, 170 MB |

With batches, what is left is the table's tree in the cache, which its
budget bounds. The transaction's writes are flat: at most 100k rows'.
Without batches, the transaction's writes still grow with the rows, about
176 bytes a row (9.84).

**Tests:**
- `exec_copystream` (new): the same input given whole and in parts of
  every size from 1 to 7 bytes, loading the same rows. In text it has
  escapes, `\r\n`, an empty field and the end marker followed by more;
  in CSV, a header, quoted commas, quoted newlines, doubled quotes and no
  final newline.
  - An error names the same line for every split.
  - A CopyFail part way loads nothing.
  - batch_rows commits ten rows in batches of three. A duplicate key in
    the third batch keeps four rows.
  - The refusals.
- `wire_copy`: its CopyFail case changed as above.

### 9.88 Tables without a primary key; CREATE TABLE AS and SELECT INTO

The user asked whether CREATE TABLE AS worked. It did not, and it could
not: lexdb required every table to have a primary key (42P16), and a table
CREATE TABLE AS makes has none. Plain `CREATE TABLE t (a int)`, common in
schemas, scripts and pg_dump's output, was refused too. Among the two ways
offered, the user chose keyless tables first, with CREATE TABLE AS on top.

**A hidden key.**
- A table made with no primary key gets a last column ROWID: a bigint,
  GENERATED ALWAYS AS IDENTITY, which is its key.
- Its identity sequence numbers the rows, as SERIAL's does, owned by the
  table and dropped with it.
- So UPDATE, DELETE, indexes, foreign keys from it, COPY, row locks and
  replication find a row by its key, as for any table: nothing below the
  catalog changed.

**Hidden everywhere it would show.** The name starts with a NUL byte, which
no statement text can hold, so no SQL names it. `hiddenName` and
`rowidKeyed` find it, and these leave it out:
- `SELECT *` and `t.*` (and so RETURNING *, views, `INSERT ... SELECT *`);
- INSERT's and COPY's columns when none are named;
- `pg_attribute`, `pg_attrdef`, `pg_depend`, `information_schema.columns`;
- `relnatts`, the `_pkey` index and constraint, and its sequence (in
  `pg_class` and the catalog's sequences).

Attribute numbers are the columns' own places, so a column added later
leaves a gap where the hidden one is, as a dropped column leaves one in
PostgreSQL. A foreign key that references a keyless table without naming
columns is 42704 "there is no primary key for referenced table".

**CREATE TABLE [IF NOT EXISTS] t [(names)] AS query [WITH [NO] DATA]**, the
query a SELECT, VALUES or WITH ... SELECT, in parentheses or not. **SELECT
... INTO [TEMPORARY | UNLOGGED] [TABLE] t** is parsed into the same.
- The query is planned. Its output names (or the names given; more names
  than columns is 42601, a name twice 42701) and types become t's
  columns. t has no primary key.
- The query's rows are then inserted. They are made whole first, because
  the query reads in the transaction the inserts write, which may hold a
  table made earlier in the block.
- The tag is PostgreSQL's: `SELECT n`, or `CREATE TABLE AS` for WITH NO
  DATA and for IF NOT EXISTS of a table already there.
- A column keeps its type's OID, not its typmod: `varchar(20)` becomes
  `varchar`.

**DROP TABLE a, b, ...** takes several names (the generated test drops
several at its end).

**Tests:** `exec_keyless`, 55 statements generated from PostgreSQL 18 by
`gen_pg.py keyless`, all the same. They cover:
- duplicate rows, UPDATE, DELETE, RETURNING *, `t.*`, a self-join;
- a unique index and ON CONFLICT on it; a view;
- the catalog not showing the hidden column, its index, its constraint or
  its sequence;
- the foreign key refused; ADD COLUMN;
- each form of CREATE TABLE AS and SELECT INTO: names, types, WITH NO
  DATA, IF NOT EXISTS, grouping, LIMIT in parentheses, WITH, VALUES;
- in a block rolled back; a duplicate column name.

**Not done:**
- ALTER TABLE ADD PRIMARY KEY on a keyless table: still 0A000, since a
  table's key cannot change. Done in 9.117;
- CREATE TABLE AS's typmods;
- a very large CREATE TABLE AS holds its result in memory while it
  inserts;
- TEMPORARY tables (the word is accepted by SELECT INTO and ignored). Done
  in 9.96.

### 9.89 Indexes on expressions

Asked for after 9.88. Alembic's probe (9.85) wrote `CREATE UNIQUE INDEX ...
ON account (lower(mail))`, the usual way to make a column unique without
regard to case, and Django's functional indexes write the same. lexdb
refused them (0A000).

**What an index holds.**
- An index column is now a table column or an expression: `(expr)`, or a
  function's call, with the column options of 9.85 after it.
- `Index.cols` holds -1 for an expression, and `Index.exprs` holds the
  expressions, their column names bare as a filtered index's predicate's
  are. The catalog row keeps them as text under flag 16; an older row
  has none.
- An entry's values come from `idxVal`: the column's, or the expression
  evaluated over the row and coerced to the expression's type
  (`exprType`, from `exprOid` over the table's columns).
- Making a key can now fail, as an expression can (a division by zero on
  a new row), so `idxPrefix`, `idxEntry` and `hasNull` return a Result and
  take the table.
- An UPDATE makes an entry only for a row the index holds: outside a
  filtered index's rows, the expression need not have a value.
- A unique index's error names the expression, as PostgreSQL's does:
  `Key (lower(mail))=(ann@x.org) already exists.`
- Foreign keys, ON CONFLICT's targets and the primary key never match an
  index with an expression, because no column number is -1.

**What is refused when the index is made, as PostgreSQL refuses it:** a
column not there (42703), an aggregate (42803), a subquery or a parameter,
and a function whose value changes over time: now() and the other clocks,
random(), gen_random_uuid(), the sequence functions, current_user. That is
PostgreSQL's IMMUTABLE rule, 42P17.

**The planner.** For an expression's place in an index, `choosePath` takes
the conjuncts comparing the same expression with a value known before the
table (`exprBounds`: `=`, `<`, `<=`, `>`, `>=`, on either side).
- "The same" means the expression qualified with the table's alias
  (`qualified`) gives the same text (`sameExpr`) as the conjunct's side.
- The bound values are coerced to the expression's type (`keyType`,
  which `pathScan` and `pathScans` now use for every place). An equality
  on all of a unique index's expressions is a lookup.
- The conditions stay and are checked on each row read, so the index only
  narrows the scan.
- Not matched yet: IN lists, LIKE prefixes, and ORDER BY by an expression.

**Kept up by ALTER TABLE.**
- DROP COLUMN drops an index whose expression names the column.
- ALTER COLUMN TYPE rebuilds the indexes whose expressions name a changed
  column.
- RENAME COLUMN renames the column inside the expressions (`renameCol`, as
  for predicates).

**The catalog.**
- `pg_index.indkey` holds 0 for an expression, and `indexprs` is not NULL
  (Django's introspection tests it, then reads `pg_get_indexdef`).
- `pg_get_indexdef` and `pg_indexes` show a call as it is and any other
  expression in parentheses, as PostgreSQL does: `(lower(mail))`,
  `(((n + id)))`.

**Two fixes on the way, found by the test generated from PostgreSQL:**
- **`exprText` wrote a whole numeric constant without its point.** 2.0
  was written as 2, which reads back as an integer, so a stored expression
  (an index's, a CHECK, a predicate, a DEFAULT) changed type: `n / 2.0`
  read back as integer division. It now keeps the point.
- **`pgExprText` wrote a call's arguments with `exprText`,** which quotes
  column names: `lower("mail")`, `length("title")` in a CHECK. A call's
  arguments are now written as PostgreSQL's deparser writes them: columns
  bare, text constants typed (`''::text`), COALESCE, NULLIF, GREATEST and
  LEAST in capitals, `date_part` with a constant field as `EXTRACT(year
  FROM born)`.
- Still not matched: the casts PostgreSQL shows where an operator's types
  differ (`price * (2)::numeric`), which need the columns' types.

**Tests:** `exec_exprindex`, 49 statements generated from PostgreSQL 18 by
`gen_pg.py exprindex`, all the same. They cover:
- unique, mixed with columns, filtered and DESC expression indexes;
- a duplicate refused;
- queries using them: `=` on either side, ranges, BETWEEN, two places, IS
  NULL;
- UPDATE, DELETE and a key changed under them;
- the catalog's rows and `pg_get_indexdef`;
- a column renamed, retyped and dropped under one;
- the refusals; two unique expression indexes over the same columns.

Alembic's probe now runs past the expression index, to CREATE TYPE ... AS
ENUM (not yet).

### 9.90 Enum types

The last thing Alembic's probe (9.85) stopped at, apart from JSON: SQLAlchemy
writes `CREATE TYPE event_kind AS ENUM ('a', 'b')` for an `Enum` column.

**The type.**
- `CREATE TYPE name AS ENUM ('label', ...)` writes a catalog row keyed by
  the type's OID (`"\x02enum\x00" + oid`), holding its name and labels
  in order.
- The OID comes from the name (`lexdb_sql.nameOid("T", key)`, moved from
  lexdb_exec's `catOid` so that the parser can use it).
- The errors:
  - a type already there: 42710;
  - a label used twice: 23505 (PostgreSQL's comes from pg_enum's unique
    index);
  - an empty label, or one longer than 63 bytes: 22P02.
- An unqualified name is the type's key as given (public's). The search
  path does not choose a schema for it, because the parser makes the OID.
- Other forms of CREATE TYPE (composite, range, base) are 0A000.

**A column of the type.**
- The parser does not know the user's types, so a type name it does not
  know is now `K_ENUM` with the OID of that name (it was 42704 at once).
  The name is noted in the statement's `seqNames` after
  `lexdb_sql.TYPE_MARK`, as catalog functions mark themselves.
- `bindSeqs` then finds the type when the statement runs, or gives 42704
  "type ... does not exist".
- A value is a text, a label: `coerce` and the row layout treat the kind
  as text.
- As a row is written (`storeRow`, `updRow`: INSERT, UPDATE, COPY, upsert,
  CREATE TABLE AS), `checkEnums` reads the type's labels and refuses a
  value not among them: 22P02 `invalid input value for enum mood:
  "angry"`. That is one catalog read per enum column per row.

**Order.** An enum orders as its labels are listed, not as texts.
- When a query is planned, a comparison (`<`, `<=`, `>`, `>=`, and so
  BETWEEN) with an enum value on either side becomes a comparison of the
  labels' places: `#enumpos(x, "mood\x1fsad\x1fok\x1fhappy")`. This is
  done to WHERE and ON in `buildQuery`, before the paths are chosen.
- An ORDER BY item of an enum type becomes its place too, in
  `planSelect`.
- `#enumpos` of a text not a label is 22P02, as PostgreSQL's cast of the
  literal is.
- So an index on an enum column, which is in the labels' text order,
  serves equality and IN only. A range uses the places, read from the
  rows.
- GROUP BY needs only equality. MIN and MAX of an enum still compare
  texts (not done).

**ALTER TYPE name ADD VALUE [IF NOT EXISTS] 'v' [BEFORE | AFTER 'w'].**
- The label is put in its place. The rows hold labels, so nothing is
  rewritten and the order of those there follows at once.
- The errors: a label there is 42710, or nothing with IF NOT EXISTS; a
  neighbour not there is 22023; a type not there is 42704.
- RENAME VALUE, RENAME TO and the rest are 0A000. A rename would have to
  rewrite the rows, and RENAME TO would change the OID, which the
  columns hold.

**DROP TYPE [IF EXISTS] name, ...:**
- refused (2BP01) while a table has a column of the type;
- CASCADE, which would drop the columns, is 0A000.

**The catalog.**
- `pg_type` has a row per enum: typtype `e`, category `E`, `enum_in` and
  `enum_out`.
- `pg_enum` is new. Its sort orders are the places 1 to n, where
  PostgreSQL gives a value added BEFORE a fraction; the order is the
  same.
- `format_type` is a catalog function now, so the statement's catalog
  lines carry the enums' names (kind `e`) and psql's `\d` shows the
  column's type by name.
- `information_schema.columns` gives `USER-DEFINED` and the type's
  schema and name as its udt.
- psql's `\dT` lists them.

**Checked:**
- Alembic's four revisions, with the enum (and the expression index of
  9.89), run up, down and up again once the JSON column is taken out.
  JSON is not built (the user's decision).
- `exec_enum`: 42 statements generated from PostgreSQL 18 by `gen_pg.py
  enum`, all the same. They cover:
  - a column with a default; a label refused;
  - `=`, `<>`, `>`, IN, BETWEEN, ORDER BY and GROUP BY in the labels'
    order, and with an index;
  - ADD VALUE BEFORE, after, twice and IF NOT EXISTS; a neighbour not
    there;
  - pg_enum, pg_type, format_type, information_schema;
  - a cast, CREATE TABLE AS, the refusals, DROP TYPE of two.

**Not done:** arrays of an enum (0A000); RENAME VALUE and RENAME TO; DROP
TYPE ... CASCADE; MIN and MAX in the labels' order; privileges on types
(USAGE); a cast of a text that is not a label is checked only when it is
written or compared.

### 9.91 UPDATE ... FROM, DELETE ... USING, and TRUNCATE

Tier 1 of design/lexdb-gaps.md's joined writes: all three were syntax
errors. ORMs write them (Django's and SQLAlchemy's bulk updates, Rails'
`update_all` with joins), and so do test suites and scripts, which clear
tables with TRUNCATE.

**The statements:**
- `UPDATE [ONLY] t [*] [[AS] alias] SET ... [FROM list] [WHERE ...]
  [RETURNING ...]`;
- `DELETE FROM [ONLY] t [*] [[AS] alias] [USING list] [WHERE ...]
  [RETURNING ...]`;
- `TRUNCATE [TABLE] [ONLY] t [*], ... [RESTART IDENTITY | CONTINUE
  IDENTITY] [CASCADE | RESTRICT]`.

lexdb has no inheritance, so ONLY and `*` change nothing. The target's
alias is new as well: UPDATE and DELETE took none before.

**The parser.**
- SELECT's FROM list is now `fromList`, shared with UPDATE's FROM and
  DELETE's USING. The list holds tables, subqueries, VALUES, functions and
  joins.
- The target and its alias are read by `dmlTarget`.
- UPDATE's SET list is now `setList`, shared with ON CONFLICT DO UPDATE. So
  a plain UPDATE takes `(a, b) = (x, y)` too.

**UPDATE ... FROM and DELETE ... USING** are planned as a query over the
target and then the list (`dmlFrom`). The list is joined to the target as
a cross join, which WHERE narrows.
- **Column order.** Tables are joined in the order written, and UPDATE and
  DELETE read rows whole. So the target's columns come first in each
  joined row.
  - The row written is that prefix (`rowPrefix`).
  - SET, WHERE and RETURNING read the whole joined row, so `RETURNING *`
    gives the FROM tables' columns too, as in PostgreSQL.
- **Each target row is changed once,** even when several FROM rows join
  it, as in PostgreSQL. `onceEach` keeps the first match by primary key,
  before the rows are locked (9.86). PostgreSQL uses whichever match its
  join gives first, so the value chosen may differ when the matches
  disagree.
- **Names, as PostgreSQL resolves them:**
  - with an alias, the table's own name no longer names it (42P01);
  - a bare column in both tables is ambiguous (42702);
  - the target named again in the list is 42712.
- **Privileges.** The FROM tables need SELECT, through `buildQuery`'s check
  (9.83). The target's checks are as before.
- **RIGHT and FULL JOINs in the list are refused (0A000).** In lexdb's
  left-to-right order they would make the target's columns NULL, where
  PostgreSQL joins the list first.
- **One difference, left as it is:** an ON in the list may name the
  target. PostgreSQL refuses this (42P01).
- EXPLAIN, Describe and the guessing of parameter types (`guessParams`)
  plan the same FROM list.

**TRUNCATE** (`truncate`) gives each table, and each of its indexes, a new
empty tree, and drops the old ones (`dropTree`, which takes the large
values' companion tree too). It is the same swap as ALTER COLUMN TYPE's
rewrite (`retype`), and like PostgreSQL's new file for the table.
- No row is deleted one by one, so the transaction holds no write per row;
  the old trees are freed when it commits. A ROLLBACK undoes it.
  Concurrent transactions meet it as they meet the rewrite's DDL.
- **Foreign keys.** No foreign key action runs.
  - A table referenced from a table outside the list is refused, as in
    PostgreSQL (0A000), with its DETAIL and HINT folded into the message.
  - CASCADE adds the referencing tables, and the tables that reference
    those.
- **RESTART IDENTITY** restarts the sequences the tables own, serial and
  identity columns alike, at their start.
  - The restart is done at once, as setval is, so a ROLLBACK does not undo
    it. PostgreSQL's restart is undone.
  - Other sequences are not touched.
- **Privileges and errors.** Each table, the cascaded ones included, needs
  TRUNCATE (`D`). A view is 42809, and a table not there 42P01.
- Its tag is `TRUNCATE TABLE`. It is a write, so a replica refuses it.

**Tests:** `exec_joinwrite`, 90 statements generated from PostgreSQL 18 by
`gen_pg.py joinwrite`, all the same. They cover:
- **UPDATE ... FROM:**
  - a table, an alias on each side, a JOIN in the list, a grouped
    subquery and VALUES;
  - a row joined twice, changed once;
  - `(a, b) = (...)`, RETURNING of both sides, no row matched;
  - a block rolled back;
  - the errors: an ambiguous column, the target twice, the hidden name,
    unknown columns.
- **DELETE ... USING:** a table, an alias with RETURNING, a subquery, rows
  joined twice, and the alias hiding the name.
- **TRUNCATE:**
  - a referenced table refused, then named with its child, and CASCADE
    through two levels;
  - CONTINUE and RESTART IDENTITY on serial and identity columns, with
    another sequence left alone;
  - a block rolled back;
  - indexes, unique ones included, working after it;
  - ONLY and RESTRICT;
  - a view, and tables not there.

**Not done:**
- `WHERE CURRENT OF` (lexdb has no cursors);
- data-modifying CTEs (`WITH d AS (DELETE ... RETURNING ...)`);
- `TRUNCATE` firing ON TRUNCATE triggers (lexdb has no triggers).

### 9.92 Built-in functions and operators

PostgreSQL's functions that applications and tools call, and lexdb did not
have ("function ... does not exist", or a syntax error). The ones that need
no table or session are in a new module, `cmd/lexdb_func.lxl`; lexdb_exec
turns values to and from it (`callFn`, called from `callAt` after
`callMisc`).

**Regular expressions** (`lib/regex`, RE2 syntax):
- `regexp_replace` (flags, or PostgreSQL 16's start and N), `regexp_match`,
  `regexp_matches` (set-returning, in a select list or FROM), `regexp_like`,
  `regexp_count`, `regexp_instr`, `regexp_substr`, `regexp_split_to_table`
  (both places) and `regexp_split_to_array`.
- `substring(x FROM pattern)`: the first group's match, or the whole match.
- **PostgreSQL's rules, kept:**
  - the flags g i c n m s p w q x (x: white space and comments dropped
    outside brackets); another is 22023;
  - without n, `.` matches a newline. That now holds for `~` and its kin too;
  - matches are found as `setup_regexp_matches` finds them: after an empty
    match the search moves one character on, and a split skips empty
    matches at the ends and just after a match;
  - the replacement's `\1` to `\9`, `\&` and `\\`;
  - the longest match is taken (RE2's leftmost-longest mode), as an ARE
    with no non-greedy quantifier prefers; with one, the shortest;
  - `\y \m \M \Y \Z` are spelled as RE2 spells them;
  - start and N below their least are 22023; 'g' where it is refused is
    22023; a bad pattern is 2201B.

**Strings:** `lpad`, `rpad`, `split_part` (a negative field counts from the
end; 0 is 22023), `concat_ws`, `md5` (lib crypto), `format` (%s %I %L %%,
`%2$s`, widths `%10s` `%-10s` `%*s` `%*2$s`, and its errors), `chr` (0 is
54000, negative 22023), `ascii`, `initcap`, `reverse`, `starts_with`,
`to_hex`, `translate`, `quote_literal`, `quote_nullable`. The SQL forms
`substring(x FROM n FOR m)` (and FROM or FOR alone), `position(a IN b)` and
`overlay(x PLACING y FROM n [FOR m])`; the parser reads a call's FROM, FOR
or PLACING (`sqlForm`) before its commas.

**Math:**
- `mod`, `div`, `gcd` and `lcm` over integers and numeric, each of the
  type PostgreSQL gives; `width_bucket` over numeric (exactly) and double
  precision; `pi`, `degrees`, `radians`, the trigonometric functions and
  the degree ones (`sind` and the rest computed as PostgreSQL does, so
  `sind(30)` is 0.5 exactly), the hyperbolic ones; `log(x)`, `log(b, x)`.
- `x ^ y`: above `*` and `/`, below a sign, left to right, so `-2 ^ 2` is 4
  and `2 ^ 3 ^ 2` 64. Double precision, or numeric when an operand is and
  neither is a float; `power` the same.
- **numeric's own `sqrt`, `exp`, `ln`, `log10`, `log` and `^`** (they were
  0A000): each to PostgreSQL's result scale (`numeric_sqrt`'s, `ln`'s from
  `estimate_ln_dweight`, `power_var_int`'s), rounded half away from zero.
  A whole exponent is multiplied out exactly while it fits 38 digits. The
  rest is computed in `Hp`, a decimal floating point of 19 digits in a
  u128 (ln by atanh's series after halving into [1, 2), exp by Taylor's
  after taking out powers of ten, sqrt by Newton's), then rounded.

**Arrays:**
- `array_append`, `array_prepend`, `array_cat`, `array_remove`,
  `array_replace`, `array_position` (with a start), `array_positions`,
  `string_to_array` (a NULL delimiter splits into characters, a third
  argument names NULL), `string_to_table`, `array_ndims`, `array_dims`;
- `@>`, `<@` and `&&`, as calls, at `||`'s level.
- **Fixed: `||` with an array** gave a text (`{1,2}{3}`). The resolver now
  makes it array_cat, array_append or array_prepend by the sides' types
  (`arrayConcat`); a literal text or NULL beside an array is read as an
  array, as PostgreSQL reads an unknown literal (so `array['a'] || 'b'` is
  22P02 there and here). Its type is the array of the elements' common type
  (`int[] || numeric` is `numeric[]`). An expression the resolver does not
  see (INSERT's VALUES) decides the same way when a side's value starts
  with `{`.
- `ARRAY[1.0, 2]` is now `numeric[]` (its type was its last element's).
- **Elements are compared as their type.** An array is its text, so the
  resolver adds to the calls that compare elements (`TYPED_FNS`) a last
  argument, a text no SQL can hold, with the arguments' type OIDs (`HINT`).
  `array_remove(array[1.0, 2], 1)` then removes 1.0.

**Settings and the session:**
- `current_setting(name [, missing_ok])` and `set_config(name, value,
  is_local)`. A statement that calls one carries `SET_MARK` among its
  `seqNames`; the session then puts its settings in the store's memo before
  it runs (`publishSettings`), the calls read them there, and `set_config`'s
  changes are made after it succeeds (`takeSetConfigs`), through the same
  code as SET (`applySetting`). `set_config('search_path', ...)`, which
  pg_dump sends, sets the path.
- **Custom settings** (a dot in the name, `myapp.user_id`): `SET`, `SET
  LOCAL`, `RESET`, `SHOW`, `current_setting` and `set_config`. They are
  rolled back with the block; a local one (`SET LOCAL`, `is_local` true)
  goes back when the block ends.
- `pg_backend_pid()` is the session's number; `txid_current()` and
  `pg_current_xact_id()` a number from a count in the memo, the same within
  a transaction and growing.

**Formatting** (PostgreSQL's formatting.c, followed closely):
- `to_char` of a date, timestamp, timestamptz and interval: every pattern
  PostgreSQL has (with FM, TH, quoted text), in the C locale;
- `to_char` of an integer, numeric, real and double precision: 9 0 . , D G
  S MI PL SG PR FM TH V RN EEEE, PostgreSQL's NUM_processor's placing of
  the sign, blanks and `#` for overflow. A float is rounded as C's printf
  rounds its exact value (`floatFixed`: `to_char(12.345::float8, '99.99')`
  is 12.35, `0.125` gives .12), to 15 digits (6 for a real);
- `to_number`, `to_date`, `to_timestamp(text, format)` (with TZH and TZM;
  no year is 1 BC, as there).

**Tests.** `exec_funcs`, 174 statements generated from PostgreSQL 18 by
`gen_pg.py funcs`, all the same: each function's cases, NULLs, `pg_typeof`
and errors; `^`'s precedence; `||` on array literals, columns, in UPDATE and
INSERT; `@>` and `&&` in WHERE; regexp_matches and regexp_split_to_table in
FROM with aliases and ORDINALITY; settings across BEGIN, COMMIT, ROLLBACK and
SET LOCAL; txid_current within a block; to_char's number and date patterns;
the new operators in a CHECK, which keeps its text and reads it again
(`exprText` writes `~`, `@>`, `<@`, `&&` and `position` as SQL). The numeric
math was also compared over about two hundred values outside the test. The
reference server was a scratch PostgreSQL 18.6 (en_US.UTF-8). The whole
lexdb suite passes.

**Differences from PostgreSQL, left as they are:**
- **The regular expressions are RE2's:** no back references (`\1` in a
  pattern), no lookahead, and `\b` is a word boundary (an ARE's is a
  backspace); RE2 takes `(?P<name>...)`, which PostgreSQL refuses. Which
  match a pattern with both greedy and non-greedy parts takes may differ.
  A pattern is compiled on each call.
- **numeric's math** is right where the result shows up to about 17
  significant digits. Past that (many decimals in an argument, `exp(45.3)`)
  the last digits may differ, and a result over 38 digits is 22003
  (lexdb's numeric limit), where PostgreSQL gives it. Near a tie the 17th
  digit may round the other way (`sqrt(0.99)`).
- `to_char`'s L is a blank and D, G are `.` and `,`: the C locale, as
  lexdb's `lc_monetary` says (the reference cluster's en_US gives `$`).
  TM, SP and FX are read and ignored.
- to_date and to_timestamp read in PostgreSQL's lenient mode only (FX is
  ignored), and fewer of their errors are checked.
- `set_config` returns the value as given (PostgreSQL shows it normalized,
  `5s`); an unknown setting without a dot is 42704 for `set_config` and
  `current_setting`, but `SET` of one is still accepted and ignored. A
  custom setting reset after use is gone (PostgreSQL keeps it, empty).
- `pg_current_xact_id()` is a bigint (PostgreSQL's xid8).
- `gcd` and `lcm` of integers check bigint's range, not integer's.
- `to_hex` of a negative number takes integer's width from the resolver's
  type; where nothing is resolved, by the value.

**Not done:** `SIMILAR TO` and `substring(x FROM pattern FOR escape)`
(0A000); multi-dimensional arrays; `array_fill`, `array_reverse`,
`array_sort`; json (a decision).

### 9.93 JOIN ... USING and NATURAL JOIN

From the small query forms of design/lexdb-gaps.md: `JOIN ... USING`
was a syntax error, and NATURAL JOIN was refused. ORMs and hand-written
SQL use USING for joins on a shared key (`JOIN dept USING (dept_id)`).

**The forms:**
- `[INNER | LEFT | RIGHT | FULL] JOIN t USING (a, ...)`;
- `NATURAL [INNER | LEFT | RIGHT | FULL] JOIN t`.

They work in a SELECT's FROM, UPDATE's FROM, DELETE's USING, views and
subqueries. `FromItem.using` holds the names, and `natural` the NATURAL.

**The join.** In `buildQuery`, as each FROM item is added, its USING
becomes an ON: `left.a = right.a AND ...`. That ON is resolved as a
written one is, so char(n)'s casts (9.94) and enums' order apply. Its
conjuncts join the item's own, so paths and hashing use them as any
equality.
- **Columns read.** A SELECT reads only the columns it names (9.31).
  USING's names count as named. NATURAL's names are known only from the
  tables, so a NATURAL JOIN reads its tables whole.
- **The left side** is the join tree since the last comma (FromItem.comma),
  as in PostgreSQL. So `FROM a, b JOIN c USING (id)` joins b and c, while
  in `a CROSS JOIN b JOIN c USING (id)` id is ambiguous.
- **NATURAL** uses the names that both sides have, in the left side's
  order. With none it is a cross join.
- **Errors, as PostgreSQL's:**
  - a name missing from either side: 42703, "specified in USING clause
    does not exist in left table";
  - a name twice on one side: 42702, "common column name ... appears more
    than once";
  - a name twice in the list: 42701.

**The merged column.** For each pair, one name stands for both sides
(`ColDef.using`).
- **Which side a bare name means:**
  - in an inner or LEFT join, the left's; the right's is marked
    `USING_HIDDEN`;
  - in a RIGHT join, the right's; the left's is hidden;
  - in a FULL join, `COALESCE(left, right)`: the left's `using` holds the
    right's name, and `colExpr` makes the call.
- `resolveName` passes over the hidden side, so a bare `dept` is not
  ambiguous. A qualified `emp.dept` or `dept.dept` still names that side
  alone, after a FULL JOIN too.
- **`*` puts the merged columns first,** then the rest of the left, then
  the rest of the right, as PostgreSQL does. `ColDef.pos` holds each
  column's place, set when the query has a USING. `t.*` gives all of t's
  columns, the hidden one included.
- WHERE, GROUP BY, HAVING, ORDER BY and the select list read the merged
  column through the same lookup. A subquery sees the same marks.

**Differences from PostgreSQL, left as they are:**
- `USING (...) AS alias` (PostgreSQL 14) is refused (0A000).
- In a subquery, a FULL JOIN's merged name means the left side, not the
  COALESCE.

**Tests:** `exec_joinusing`, 57 statements generated from PostgreSQL 18 by
`gen_pg.py joinusing`, all the same. They cover:
- inner, LEFT, RIGHT and FULL joins with USING, and with two names;
- `*`, `e.*` and `d.*`, bare and qualified names;
- a chain of three, NATURAL with and without common names, NATURAL LEFT
  and FULL;
- WHERE, GROUP BY, HAVING and ORDER BY on the merged column;
- a view and a FROM subquery over a USING join, a scalar subquery beside
  one (its bare name its own table's, as in PostgreSQL), UPDATE ... FROM
  with one;
- the comma's join tree;
- after the merge with 9.94: char(3) against char(5) through USING and
  NATURAL, a qualified name after a FULL JOIN, and `count(*)` over a USING
  join (the columns read);
- the errors.

(0A000; done in 9.94); multi-dimensional arrays; `array_fill`,
`array_reverse`, `array_sort`; json (a decision).

### 9.94 DISTINCT ON, FETCH FIRST, row comparisons, char(n) and other small forms

Item 2 of design/lexdb-gaps.md's proposed order: the small query forms
applications meet, each refused or a syntax error before. `JOIN ... USING`
and `NATURAL JOIN`, of the same item, are 9.93.

**DISTINCT ON (exprs).**
- Planned as PostgreSQL's `transformDistinctOnClause`. The ORDER BY items
  that are DISTINCT ON's come first, else 42P10. The DISTINCT ON
  expressions ORDER BY lacks are sorted by after it.
- Items are matched by text; a position or an output name means that
  output column's expression (`outText`), as both clauses read them.
- After the sort, the first row of each run of equal keys is kept: the
  first `donKey` sort values, NULLs equal. This is before OFFSET and LIMIT.
- Such a query always sorts: no index order, no top-N cut, not streamed.
- With FOR UPDATE it is 0A000, as in PostgreSQL.

**FETCH FIRST | NEXT [n] ROW | ROWS ONLY | WITH TIES**, after `OFFSET n
[ROW | ROWS]` or before it.
- FETCH is LIMIT. Its n is a constant, a parameter or in parentheses; 1
  when not given.
- LIMIT with FETCH, or OFFSET twice, is 42601.
- WITH TIES keeps the rows whose ORDER BY values equal the last row kept.
  Without ORDER BY it is 42601, and with SKIP LOCKED 42601, as in
  PostgreSQL. With FOR UPDATE it is 0A000 here, where PostgreSQL allows it.

**Row comparisons.** `(a, b)` and `ROW(a, b)` are the call `row`, and are
only compared. The parser expands each comparison into its fields'
(`rowCmp`), with PostgreSQL's NULL rules:
- `=` is the pairs ANDed, `<>` ORed.
- `(a, b) < (c, d)` is `a <= c AND (a < c OR (a = c AND b < d))`.
  - The first conjunct is true whenever the whole is, and lets an index on
    a serve the comparison as a range.
  - So keyset pagination, `WHERE (a, b) > ($1, $2) ORDER BY a, b LIMIT n`
    on a two-column key, reads from a's bound. b's bound is checked on
    each row read, where PostgreSQL's index starts exactly there.
- Also expanded: IN lists of rows (the equalities ORed), NOT IN, BETWEEN
  [SYMMETRIC] (`cmpOf`), IS [NOT] NULL (each field), IS [NOT] DISTINCT
  FROM.
- Rows of unequal length are 42601.

**A row against a subquery:** `(a, b) op (SELECT x, y ...)`, `IN
(SELECT ...)`, `= ANY` and `<> ALL`.
- `rowSub` makes a scalar subquery over a derived table, `(SELECT ... FROM
  (subquery) AS "#row"("#1", "#2"))`, which the row's columns reach as
  outer values.
- For op, it gives the row comparison of the one row: NULL for no rows,
  21000 for two.
- For IN, it gives the best of the rows' answers: true, else NULL, else
  false (as max over 2, 1, 0).
- It is correlated, so it runs once per outer row: no hash, no index.
- Too many or too few columns is 42601. A subquery or window call inside
  such a row is 0A000.
- A row anywhere else (`SELECT (1, 2)`) is 0A000: lexdb has no composite
  values.

**char(n), character(n), bpchar** (OID 1042; its array 1014). `char` and
`character` alone are char(1); `bpchar` has no length.
- **Values.** A value is kept and shown padded with blanks to n. An
  assignment longer than n is 22001 unless only blanks are cut; an explicit
  cast cuts anything (`bpcharOf`).
- **Casts put in by the resolver.** A value carries no type, so `resolve`
  puts in the casts PostgreSQL's types imply:
  - `#bptrim(x)` (the blanks taken off) wherever PostgreSQL casts bpchar to
    text: `||`, a cast to text or varchar, and a comparison with a text;
  - the same for the text functions (`length`, `upper`, `substr`,
    `string_agg` ...). These keep the blanks, as PostgreSQL's do:
    `concat`, `concat_ws`, `format`, `octet_length`, LIKE, SIMILAR TO, `~`,
    COALESCE, CASE, GREATEST, LEAST, the other aggregates and the window
    functions (`bpKeeps`);
  - a comparison of a char with a char, a literal, a parameter or a varchar
    compares both without their blanks (`bpCmp`). `=` between a char(n)
    column and a value pads the value to n instead (`#bppad`), so an index
    serves it; IN lists the same. NULLIF and IS DISTINCT FROM the same.
  - IN (subquery) compares without blanks on both sides (`inVal`).
- **Stored expressions:** a CHECK, an index's predicate and a DEFAULT get
  the same casts when they are evaluated (`bpEval`, `bpFix`).
- **Assignment:** a char given to a text or varchar column (UPDATE's SET,
  DO UPDATE's SET, INSERT ... SELECT) loses its blanks.
- **The catalog:** pg_type's rows; `format_type` gives `character(n)` or
  `bpchar`; atttypmod is n + 4; information_schema gives `character` and the
  lengths; psql's `\d` shows `character(3)`.

**CREATE INDEX [CONCURRENTLY] ON t (...)** without a name takes
PostgreSQL's (`chooseIndexName`, after `ChooseIndexName`).
- The name is t, the columns' names joined by _, and `idx`: `t_a_b_idx`.
- An expression's name (`indexColName`) is its call's name (`t_lower_idx`),
  a cast's operand's (else its type's), `case`, or `expr`.
- A name given twice is numbered: `t_a_a1_idx`.
- It is cut to 63 bytes as `makeObjectName` cuts, the longer part first.
- While a relation of t's schema has the name, `idx1`, `idx2` and on are
  tried.
- A unique index is `_idx` too, as PostgreSQL's CREATE UNIQUE INDEX.
- IF NOT EXISTS without a name is 42601.

**SIMILAR TO, NOT SIMILAR TO [ESCAPE e], `substring(x SIMILAR p ESCAPE
e)`, `substring(x FROM p FOR e)`** (`lexdb_func.similarRe`). The pattern
is turned into a regular expression as PostgreSQL's `similar_to_escape`
turns it:
- `%` is `.*`, `_` is `.`, `(` is `(?:`; `.`, `^`, `$` and `\` are literal;
  a bracket is passed as it is;
- the escape character makes the next character literal (a letter: its
  class, `\d`). The default is `\`; `''` means none; a longer one is 22025;
- the whole is anchored, `^(?:...)$`, and `.` matches a newline;
- two escape-double-quotes divide it, `^(?:a){1,1}?(b){1,1}(?:c)$`, and
  substring gives b; a third is 2200C.

**x [NOT] LIKE | ILIKE ANY | SOME | ALL (array or subquery)** is the call
`any like`, `all not like` and the like.
- The NOT is each element's, as in PostgreSQL.
- `quantified` gives ANY's and ALL's NULL rules.
- A subquery is read as `ARRAY(subquery)` (`arrayOfSub`).
- `x op ANY | ALL (subquery)` for the other comparison operators is done
  the same way. It was 0A000 (only `= ANY` and `<> ALL` are IN), so
  exec_any's expectation changed.

**BETWEEN SYMMETRIC** is `(x >= a AND x <= b) OR (x >= b AND x <= a)`, as
PostgreSQL's parser writes it. ASYMMETRIC is accepted.

**percent_rank() and cume_dist()** are double precision, computed as
floats (they were numeric). exec_window's described type changed.

**VACUUM, ANALYZE (ANALYSE), CHECKPOINT, REINDEX and CLUSTER** are
`S_MAINT`. lexdb has nothing for them to do, so they are checked as
PostgreSQL checks them, do nothing, and give its tags (`maint`).
- **The forms:**
  - `VACUUM [(options)] [FULL] [FREEZE] [VERBOSE] [ANALYZE] [[ONLY] t
    [(cols)], ...]`, and ANALYZE the same;
  - `REINDEX [(options)] {INDEX | TABLE | SCHEMA | DATABASE | SYSTEM}
    [CONCURRENTLY] [name]`;
  - `CLUSTER [(options)] [VERBOSE] [t [USING index]]`.
- **The checks:**
  - an unknown option is 42601;
  - columns without ANALYZE, FULL with PARALLEL, and REINDEX SYSTEM
    CONCURRENTLY are 0A000;
  - a table not there is 42P01;
  - a column not there is 42703, and one named twice 42701;
  - an index not there is 42P01, or 42704 for CLUSTER; an index not the
    table's is 42809;
  - a schema not there is 3F000; a database other than lexdb 0A000;
  - REINDEX and CLUSTER of a view are 42809 (VACUUM and ANALYZE accept a
    view, where PostgreSQL warns).
- `t_pkey` is found, though lexdb keeps no index apart from the table for
  it.
- **In a block, 25001:** VACUUM; REINDEX CONCURRENTLY, DATABASE and SYSTEM;
  CLUSTER without a table.

**GROUP BY ROLLUP, CUBE, GROUPING SETS and (), GROUP BY DISTINCT, and
GROUPING()** are built.
- **The parser** (`groupBy`, `groupItem`) crosses the items' sets: ROLLUP's
  prefixes; CUBE's subsets, the larger first as PostgreSQL lists them, at
  most 12 elements; GROUPING SETS' items one after another, nested ones
  too.
  - An element may be `(a, b)`; `GROUP BY (a, b)` is `a, b`.
  - Each expression goes in `group` once, and `gsets` holds the sets as
    places in it.
  - DISTINCT drops a set listed again.
- **The planner** makes, per set, its select list, ORDER BY and HAVING
  (`setSubst`):
  - an expression grouped by but not in the set is NULL;
  - GROUPING(a, ...) is its bits, the first argument's highest, 1 for an
    argument not in the set. It is cast, so ORDER BY does not read it as a
    column's place;
  - a plain GROUP BY is one set of all, its GROUPING() 0;
  - a GROUPING argument that is not grouped by, or GROUPING without GROUP
    BY, is 42803.
- **Execution:** each row joins a group of each set, keyed by the set and
  its values (`addToGroup`). The batched grouping (9.47) does not run.
  With no rows, each empty set gives its group, so `ROLLUP(a)` over nothing
  gives one row, as in PostgreSQL.

**Tests.** `exec_forms`, 300 statements generated from PostgreSQL 18 by
`gen_pg.py forms` (a new suite, seed 94), all the same. The reference
server was a scratch PostgreSQL 18.6 (en_US.UTF-8). They cover:
- percent_rank's and cume_dist's values and types;
- each maintenance statement, its options, errors, views, and its
  behaviour in a block;
- BETWEEN SYMMETRIC with NULLs and in WHERE;
- LIKE, ILIKE and NOT LIKE ANY and ALL over arrays, NULLs and subqueries;
  `> ALL` and `< ANY` over subqueries, correlated too;
- SIMILAR TO's operators, escapes, brackets, classes and errors;
  substring's three forms and their separators;
- DISTINCT ON:
  - with ORDER BY's directions, positions and aliases, expressions,
    grouping, windows and joins;
  - LIMIT, OFFSET and FETCH, in a subquery, a CTE, a view and IN;
  - its 42P10, and FOR UPDATE;
- FETCH FIRST's forms and errors; WITH TIES with NULLs, OFFSET, grouping,
  UNION, VALUES and IN;
- unnamed indexes: columns, expressions, repeats, numbering past a table of
  the name, a schema, long names, `pg_indexes`;
- row comparisons:
  - each operator with NULLs; IN lists; IS NULL and IS DISTINCT FROM;
  - in WHERE, correlated and not;
  - against subqueries with =, <, IN, NOT IN and = ANY, and their errors;
  - keyset pagination on a two-column key, BETWEEN of rows;
- char(n):
  - casts, padding, lengths and the text functions;
  - comparisons with texts, varchars, literals and chars of other lengths;
  - a char(3) key looked up, IN lists, ranges, LIKE;
  - joins, GROUP BY, DISTINCT, aggregates, UPDATE, RETURNING, ON CONFLICT;
  - CHECK, DEFAULT and a filtered index over one; INSERT ... SELECT into
    text and varchar;
  - information_schema, `pg_attribute`, `format_type`, `pg_type`, CREATE
    TABLE AS, ALTER COLUMN TYPE;
  - IN (subquery), correlated too;
- ROLLUP, CUBE, GROUPING SETS (nested, mixed with plain columns, DISTINCT),
  `()`, GROUPING with its errors, HAVING, FILTER, ORDER BY GROUPING, no
  rows, char columns.

The whole lexdb suite passes.

**Differences from PostgreSQL, left as they are:**
- **char:**
  - ORDER BY, GROUP BY, DISTINCT, MIN, MAX, GREATEST and LEAST compare the
    padded values. For a char(n) column's values, all n long, that is the
    same order, except where a character below the blank (a tab) follows a
    common start. For bpchar without a length, `'a'` and `'a '` are two
    groups where PostgreSQL has one.
  - A range (`<`, `>`, BETWEEN) on a char column, and an index on an
    expression over one, do not use the index: the resolver's casts change
    the expression. The results are right.
  - The elements of an array of char(n) are not padded.
  - `pg_get_constraintdef` shows `'x'::text` where PostgreSQL shows
    `'x'::bpchar`.
  - INSERT ... VALUES of a char expression into a text column keeps its
    blanks.
- **SIMILAR TO's substring:** PostgreSQL's ARE makes its first part as a
  whole as short as can be. Here each of that part's quantifiers is made
  non-greedy, under Perl's rules. Patterns whose first part has
  alternatives may divide otherwise. The regular expressions are RE2's
  (9.92).
- **Rows against subqueries** run once per outer row.
- **CLUSTER t without USING** is accepted. PostgreSQL gives 42704 unless t
  was clustered before; lexdb keeps no clustered index.
- **The maintenance statements:**
  - those not in a block are accepted in a read-only transaction and on a
    replica;
  - a catalog table (`VACUUM pg_class`) is 42P01.
- **FOR UPDATE with WITH TIES** is 0A000.
- **Index names** come from lexdb's own call names, which differ for a few:
  `trim` is `btrim`, `extract` is `date_part`.

**Not done:**
- window functions in a query with grouping sets (0A000);
- the primary key's functional dependency with grouping sets (a column must
  be grouped by);
- row values outside comparisons (composite types);
- `(SELECT x, y) = (a, b)` with the subquery on the left.

### 9.95 Session time zones and AT TIME ZONE

Item 1 of design/lexdb-gaps.md's order. `SET timezone` was accepted and
ignored, so a timestamptz was always shown and read in UTC: a silent wrong
answer. Now the session has a time zone, as PostgreSQL 18's.

**Setting it** (`lexdb_time.settingZone`, as PostgreSQL's `check_timezone`):
- `SET [SESSION | LOCAL] TIME ZONE value | LOCAL | DEFAULT`, `SET
  timezone = | TO value | DEFAULT`, `RESET timezone`, `RESET TIME ZONE`,
  `RESET ALL`, `set_config('timezone', ...)`, and TimeZone as a startup
  parameter (pgJDBC sends it). `SHOW TIME ZONE` and `SHOW timezone`
  (column `TimeZone`), `current_setting('TimeZone')`.
- **A name**, matched without regard to case: `europe/london` is shown
  `Europe/London`, the file's spelling (`zoneNamed` looks each part up in
  its directory when the exact name is not a file).
- **A number of hours** (`-5`, `5.5`, `'+5'`), and `INTERVAL '...' [HOUR
  [TO MINUTE]]`: east of UTC, the SQL sign. They are named as PostgreSQL
  names them, `<-05>+05`, `<+05:30>-05:30` (`fixedZone`). Under 168 hours;
  no months or days.
- **Any other text is a POSIX rule**, its sign west: `'+05:30'` is five
  and a half hours west, `UTC+3` three hours west, `EST5EDT`, `<+0330>-3:30`.
- **LOCAL, DEFAULT and RESET** give lexdb's default, UTC: lexdb has no
  server configuration.
- **An unknown zone** is 22023 `invalid value for parameter "TimeZone":
  "..."`.
- **Transactions:** SET LOCAL and `set_config(..., true)` last to the
  block's end (`localUndo`); a block rolled back takes its SET back
  (`savedZone`), as the other settings.

**The carrier.** `lexdb_time.Zone` is a value record: the name SHOW gives,
and either a fixed offset or `Option[task.Frozen[tz.Zone]]`, the rules.
- **Why it travels with the statement.** Sessions are tasks on one
  thread, and a statement parks in the middle: its turns every 0.1 ms, a
  row-lock wait, a disk read, a socket send. A global "current zone"
  would be another session's by the time the statement reads it again.
  Globals must be copy types anyway (SPEC 5.2).
- **The path:** the Session's `zone` is copied to each statement's
  `Txn.zone` (as `path`: in `runStmt`, at BEGIN, and on a SET in a block).
  From there it goes to `SeqEnv.zone`, which eval reaches as `env.seq`
  (`envZone`; UTC with no session). The wire takes the session's.
- **The zones** are loaded once for the program: `var ZONES: once
  task.Shared[ZoneReg]`, by lower-case name, with the names that are none.
  A file is read outside `with` (the read may park). A Zone costs a count
  to copy; UTC and fixed offsets have no rules.
- **The functions with a zone:** lexdb_time's `fmtTstz`, `parseTstz`,
  `parseDate` and `parseTs` ('today'), `tsToTstz`, `tstzToTs`, `tstzPlus`,
  `extractTs`. In lexdb_exec, zone-aware variants sit beside the zone-free
  functions: `textZ`/`textOut` beside `text`, `coerceZ` beside `coerce`,
  `compareZ`/`compareTime` beside `compare`, `arithZ` beside `arith`, and
  `callAt`, `callTime` and `callFn`. The zone-free ones (about 190 callers)
  stay UTC. For UTC, `coerceZ` and `textOut` return at once; compare and
  arith look at the zone only for the time kinds.
- **Where the zone is used:**
  - eval's comparisons, arithmetic, `||`, casts and calls;
  - the index path's bounds (`pathScans`) and hash join keys;
  - values stored by INSERT, UPDATE, ON CONFLICT, COPY FROM and ALTER
    COLUMN TYPE, and DEFAULTs (`defaultValue` now gets the statement's
    session: `DEFAULT current_date` is the session's date, and `now()` the
    transaction's start, where it was the clock);
  - VALUES lists, `generate_series`, and parameters at Bind
    (`Session.paramVals`);
  - the wire's DataRows and COPY TO (`textOut`, by the column's type);
  - the batches' constants: `bValCmpOf` reads a text constant as the date
    or time column's type in the zone, and leaves a constant of another
    time kind to the row path when the zone is not UTC.
- **Plans:** nothing zone-dependent is folded when a plan is made. The plan
  cache's key has the zone's name anyway when it is not UTC, as it has the
  role's (9.83).

**PostgreSQL's rules for a local time** (`Zone.toUtc`, after
`DetermineTimeZoneOffset`):
- one in a spring-forward gap is read with the offset before the change:
  02:30 on the day New York's clocks go forward is 03:30-04;
- one that happens twice is the later instant, the offset after the change.
  `tz.instantOf` takes the earlier, as Python does, so lexdb does not use
  it. Its comment now says so.

**Output.** Offsets as PostgreSQL writes them: `+01`, `+05:30`, `-03:30`,
and the LMT era's seconds (`-00:01:15`).

**Input.** A timestamptz without a zone is read in the session's. With one:
- an offset;
- an abbreviation: PostgreSQL's Default set, 195 of them; those whose
  meaning changed over time (MSK) are fixed at today's offset;
- a zone's name or a POSIX rule.
An unknown name is 22023 `time zone "x" not recognized`, as PostgreSQL
spells it, in lower case.

**The functions:**
- **Casts** between date, timestamp and timestamptz (and to time and text)
  are in the session's zone; so are comparisons across them, IN, GREATEST,
  LEAST and NULLIF. GREATEST and LEAST now give the common type, so a
  timestamp among timestamptz is converted.
- **`timestamptz ± interval`:** the months and days in the zone, so a day
  across a change is 23 or 25 hours. `generate_series(timestamp | timestamptz,
  ..., interval)` is new and steps the same way.
- **`extract`/`date_part`:** a timestamptz's fields in the zone, and
  `timezone`, `timezone_hour` and `timezone_minute` (a timestamp's are
  0A000, as PostgreSQL's).
- **`date_trunc`:** a timestamptz is cut in the zone, and a day or more is
  read back by the rules above. `date_trunc(field, x, zone)` cuts in that
  zone.
- **`age`** takes a timestamptz's calendar in the zone.
- **`current_date`, `localtimestamp`, `current_time`, `localtime`** are
  the transaction's start in the zone.
- **`to_char`:** `TZ` and `tz` give the abbreviation (`IST`, `+05`, `LMT`,
  `""` for a POSIX rule without one); `OF` gives `+05:30` (`FMOF` `+5:30`);
  `TZH` and `TZM`. A timestamp gives `""` and `+00`.
- **`to_timestamp(text, format)`:** without TZH it reads in the zone.
- **`make_timestamp` and `make_timestamptz`** (with an optional zone) are
  new.
- **AT TIME ZONE:**
  - the parser makes `x AT TIME ZONE z` the call `timezone(z, x)`, and `x
    AT LOCAL` the call `timezone(x)` (PostgreSQL 17's). It binds tighter
    than `^`, as PostgreSQL's AT does;
  - a timestamptz gives the local timestamp there;
  - a timestamp is read there and gives a timestamptz;
  - a date or an untyped text is a timestamptz first, as PostgreSQL
    resolves them;
  - the zone is an abbreviation, a name or a POSIX rule (`atZone`, as
    PostgreSQL's `DecodeTimezoneName`: `'+5'` is five hours west here, not
    east as in SET), or an interval (east; months or days are 22023).

**The wire.** ParameterStatus `TimeZone` goes out at the start with the
session's zone. After that it goes before ReadyForQuery whenever the zone
differs from what the client was last told: after SET, `set_config`, a
block's end undoing SET LOCAL, or ROLLBACK. That is when PostgreSQL reports
a GUC_REPORT setting. No other parameter is sent again: none of them can
change in lexdb. A bad TimeZone at the start is a FATAL 22023.

**Arrays of timestamptz** are kept as text (9.27), each element with its
offset, in UTC: the form is the same whatever the zone that stored them.
- Their elements are read in the session's zone on the way in.
- They are shown in the session's zone on the way out: `textOut` rewrites
  each element for a column of type `timestamptz[]`, on the wire and in
  COPY TO.
- An element taken out (`x[i]`, `unnest`) is that text with the type
  timestamptz, and is shown the same way.

**Still UTC** (no session there):
- CHECK constraints;
- index expressions and partial index predicates. PostgreSQL refuses an
  index expression that depends on the zone (`tstz::date`, `date_trunc` of
  a timestamptz) as not IMMUTABLE. lexdb accepts it and computes it in
  UTC, so a query on such an expression from another zone may get
  different answers by the index than without it;
- a partial index's implication check (`constVal`);
- a DEFAULT checked at CREATE TABLE (only checked);
- the catalog's text of a timestamptz literal (`exprText`; it carries
  `+00`, so it reads back the same);
- `json_build_object`;
- the text functions given a timestamptz without a cast (`length`,
  `upper`, ...). `||`, `concat`, `concat_ws` and `format` do use the zone;
- a window's RANGE offset on a timestamptz (`rangeTarget`).

**Differences from PostgreSQL:**
- the default zone is UTC; `log_timezone` stays UTC;
- the abbreviations are fixed: no `timezone_abbreviations` setting, no
  `pg_timezone_names` or `pg_timezone_abbrevs`. `pg_settings` has no rows,
  so none for TimeZone;
- `time with time zone` is still refused, so `current_time` is a time;
- zones with leap seconds (`right/UTC`) are accepted where PostgreSQL
  refuses them;
- `DISCARD ALL` does not reset the zone (9.96: it does now);
- a view's definition shows AT TIME ZONE as `timezone(z, x)`;
- the startup check comes before authentication.

**Tests:**
- **`exec_tz`**, 203 statements, a new `gen_pg.py` suite (seed 95, against
  a scratch PostgreSQL 18.6 started with `timezone=UTC`), all the same. Its
  queries SET timezone themselves. The test program now shows values as
  the session's client sees them (`Session.text`), which changes nothing
  for the suites made under UTC. It covers:
  - SET's forms and errors, SHOW, `current_setting` and `set_config`;
  - output in London, St John's, Kolkata, Lord Howe, LMT and BC;
  - input in the DST gap and overlap of London, New York and Lord Howe's
    half hour, with offsets, abbreviations and names;
  - casts and comparisons across the types; `||`, `concat` and `format`;
  - a day across DST, and `generate_series`;
  - `extract`, `date_trunc` (two and three arguments), `age`, `to_char`'s
    zone patterns, `to_timestamp`, `make_timestamptz`;
  - AT TIME ZONE every way, and AT LOCAL;
  - `current_date` and the rest checked against `now()` in two zones a day
    apart;
  - DEFAULT `current_date`, `localtimestamp` and `now()`;
  - a column stored under Kolkata and read under London and UTC: its
    index, ranges, grouping and UPDATE;
  - arrays; SET LOCAL, COMMIT and ROLLBACK.
- **`exec_tzsessions`:** two sessions in tasks of their own.
  - A (Kolkata) runs three queries over 60000 rows. Each row's text,
    offset, hour and AT LOCAL are checked in the statement itself.
  - Meanwhile B changes its zone (New York, Lord Howe, SET LOCAL London)
    between short queries, about 85 of them while A's run, so they interleave
    inside A's statements.
  - Each sees only its own zone, every row. This is the reason for the
    carrier: a global zone would fail it.
- **`wire_tz`**, a raw client:
  - ParameterStatus at the start, after SET, SET LOCAL and COMMIT,
    ROLLBACK and `set_config`; none after a failed SET or a SET to the same
    zone;
  - rows and arrays in the zone;
  - a timestamptz parameter bound in it;
  - COPY TO;
  - TimeZone as a startup parameter, and a bad one;
  - two connections with different zones, their queries interleaved.
- `exec_time` (made under UTC) passes unchanged. The whole lexdb suite
  passes, 89 tests.

Found on the way:
- `DEFAULT current_date` (and `localtimestamp`, `current_time`) made a
  table that could not be read back (XX001): the catalog wrote the call as
  `current_date()`. Its text is now `current_date`.
- `generate_series` refused timestamps.

**Not done:**
- `generate_series(..., zone)` and `date_add`/`date_subtract` with a zone
  (PostgreSQL 16's);
- `timezone(zone, timetz)`;
- `pg_timezone_names`;
- the zone in the places listed as UTC above.

### 9.96 Temporary tables

From tier 2 of design/lexdb-gaps.md. `CREATE TEMP TABLE` was refused, and
`SELECT ... INTO TEMPORARY t` made a permanent table without a word (9.88).

**The statements:**
- `CREATE [GLOBAL | LOCAL] {TEMPORARY | TEMP} TABLE [IF NOT EXISTS] t (...)
  [ON COMMIT PRESERVE ROWS | DELETE ROWS | DROP]`, with all a table has:
  keys, the hidden key of a keyless table (9.88), defaults, serial and
  identity columns, CHECK, UNIQUE, foreign keys, indexes on columns and on
  expressions, ALTER TABLE, COPY. GLOBAL is accepted; PostgreSQL's warning
  is not sent (lexdb sends no notices).
- `CREATE TEMP TABLE t [(names)] [ON COMMIT ...] AS query`, `SELECT ...
  INTO [GLOBAL | LOCAL] TEMP[ORARY] [TABLE] t`.
- `CREATE TEMP SEQUENCE`, `CREATE [OR REPLACE] TEMP VIEW`. A view that reads
  a temporary relation is temporary, as in PostgreSQL (without its
  NOTICE); named in a permanent schema it is 42P16.
- `CREATE TABLE pg_temp.t` makes a temporary table, as PostgreSQL does.
- `DISCARD TEMP | ALL | PLANS | SEQUENCES`. DISCARD ALL drops the
  temporary objects, does RESET ALL and releases the advisory locks; in a
  block it is 25001. PLANS and SEQUENCES do nothing (kept plans follow the
  catalog anyway; currval is kept).
- `CREATE UNLOGGED TABLE` is accepted, as a table like any (logged), as
  SELECT INTO UNLOGGED was.

**The temporary schema.** A session's temporary objects are in its own
schema, `pg_temp_N`, N its number (`Session.id`). It is made when the
session first makes one (`useTmp`) and stays to the session's end, as
PostgreSQL's does.
- Statements carry it (`Txn.tmp`, set with the path in `runStmt` and at
  BEGIN), and their path starts with it (`withTmp`, `Session.txnPath`), so
  for relations it is searched first and a temporary table hides a
  permanent one of its name. A path that names `pg_temp` puts it there
  instead.
- New unqualified permanent names never go in it (`createSchema`).
- `pg_temp.t` names it (`tmpQual`). Another session's (`pg_temp_7.t`) is
  0A000 `cannot access temporary tables of other sessions` when it holds
  the name, as PostgreSQL's (its DROP too, which PostgreSQL allows its
  owner), 42P01 otherwise.
- **`public.t` as written.** The parser made `public.t` the key `t`, so a
  temporary `t` found first on the path would have hidden it. Where a
  statement reads or writes a relation (FROM, INSERT, UPDATE, DELETE,
  COPY, TRUNCATE, DROP TABLE and VIEW, ALTER TABLE, CREATE INDEX ON, and
  CREATE TABLE, VIEW and SEQUENCE), the name is now kept as written
  (`lexdb_sql.rname`, `public` QSEP `t`), and the executor's lookups make it
  `t` (`catKey`, `findSeq`, `createKey`). This also fixes `public.t` with
  another schema's `t` earlier on the path (9.20 found that one).
- Types are not looked up there (`CREATE TYPE pg_temp.x` is 0A000); lexdb
  has no user functions.

**Where they are kept: the catalog and the store, logged.** A temporary
object is catalog rows and trees like a permanent one, under its schema's
keys: `pg_temp_N` QSEP name, and the index, sequence and owner rows after
`\x01`, `\x04` and `ACL_PRE r:` (`lexdb_base.tempCatKey`). Its writes go
through the log, checkpoints and the cache like any.
- Why: it needed nothing new below the catalog, and every path (snapshots,
  savepoints, large values, COPY, row locks, ROLLBACK) works for it as it
  is. Unlogged trees would need the store to keep trees out of the log
  and the checkpoint, and recovery and the replicas to know of them.
- The cost: temporary writes are as durable as any. A temporary DDL commit
  waits for a log flush (a permanent one does too), as does an autocommit
  write to a temporary table. PostgreSQL writes no WAL for them. Their
  writes also fill the commit check's write log (`WLOG_MAX`, 9.19) and the
  cache like any.
- **Crash and restart.** Session numbers are counted in memory from 1 at
  each start (they are not reused while the store is open), so a new
  session 1 would meet a crashed session 1's leftovers. `bootstrap` drops
  every temporary schema's objects when the store opens (`dropLeftTemps`),
  in one transaction, before any session runs. That covers a crash and a
  server stopped with sessions open (its connections are cut off without
  `Session.close`).
- **Replicas** follow the log, so they get the rows and trees, and the
  master's drops. A replica refuses to make temporary objects, as it
  refuses any write (25006): its sessions have none, so none of the
  master's is on their path, `pg_temp_N.t` is 0A000 there, and catalog
  scans leave them out. DISCARD TEMP there drops nothing. (Since 9.137
  phase 5 the SQL Server door's #temporary tables and table variables are
  allowed on a replica, kept in its memory, never logged.)

**Catalog contention: temporary DDL does not disturb other sessions.**
DDL bumps the catalog's version, one row (`CAT_VERSION`). Statements read
it: a kept plan's key (`select`), and the catalog summary of a statement
with a catalog relation or function (`bindCatalog`). A read-write block
that read it fails at COMMIT (40001) once another commit wrote it, and
every session's kept plans are made again. Applications that make a
temporary table per request would make every other session's blocks fail.
So:
- **Temporary DDL bumps only its session's version** (`bumpFor`,
  `tmpBump`): a count in the memo (`tmpVerKey`), part of the session's plan
  keys and of the wire's description version (`pathVersion`). A ROLLBACK
  (or ROLLBACK TO, or a failed commit) of a transaction that did such DDL
  bumps it again (`tmpUndo`), since the memo is not undone.
- **Their rows are under keys no other session reads.** The scans of the
  whole catalog (`catSnap`, `bindCatalog`'s owners, `allSeqs`) go round the
  range of every `pg_temp_` key (`catScan`): they read it quietly (not
  noted for the commit's check) and leave out other sessions' rows.
  Point reads only ever name the session's own keys, or another's by an
  explicit `pg_temp_N`.
- **The wire's catalog change count** (`Store.changes`, which keeps
  descriptions, 9.17) does not count temporary keys.
- **Temporary DDL reads only its own keys** (and roles and owners): a
  temporary relation's dependent views are looked for in its schema only
  (`dependentViews`), its owned sequences likewise (`dropOwnedSeqs`), and
  a temporary sequence's id does not read the catalog's version. So other
  sessions' permanent DDL does not make it fail either, except through
  roles and grants.
- **Measured** (`exec_tempsessions`): four sessions run 30 read-write
  blocks each (a read, a pg_class count, an update of their own row) while
  a fifth makes and drops temporary tables, indexes, views and sequences
  in 60 rounds. None fails. With temporary DDL bumping the shared version,
  108 of the 120 blocks failed (40001); with the catalog scans not going
  round the temporary range, 108 too.

**ON COMMIT.** A temporary table keeps DELETE ROWS or DROP in its catalog
row (`Table.onCommit`, a last byte). The session keeps the DELETE ROWS
tables' keys (`Session.onCommit`), and the transaction the ones it made
(`Txn.onCommit`). Before a commit that wrote (`onCommitDo`, in `runStmt`):
- ON COMMIT DROP tables are dropped (with their views), so one made in a
  block lasts to its end, and one made outside a block is gone at once;
- ON COMMIT DELETE ROWS tables that hold rows get new, empty trees, as
  TRUNCATE (9.91), the old ones freed with the commit. A table that is
  not DELETE ROWS referencing one that is: 0A000 `unsupported ON COMMIT
  and foreign key combination` at the commit, as in PostgreSQL;
- a ROLLBACK drops nothing it did not make, and empties nothing.

**PostgreSQL's restrictions, its SQLSTATEs:**
- a foreign key from a temporary table to a permanent one, or back: 42P16
  `constraints on temporary tables may reference only temporary tables`
  (and `permanent ... permanent`);
- `CREATE TEMP TABLE s.t` (and a sequence or view) in a permanent schema:
  42P16 `cannot create temporary relation in non-temporary schema` (3F000
  first if s does not exist);
- ON COMMIT on a permanent table: 42P16;
- `ALTER TABLE ... SET SCHEMA` into or out of a temporary schema: 0A000;
- **READ ONLY blocks**, checked against PostgreSQL 18: INSERT, UPDATE,
  DELETE (and COPY FROM) on a temporary table are allowed (`tempWrite`);
  CREATE TEMP TABLE, TRUNCATE, DISCARD TEMP are 25006. Their writes read the
  block's snapshot with its own writes; no other session writes the
  table.
- Privileges: anyone may make temporary objects (PostgreSQL's TEMP on the
  database, granted to PUBLIC): the temporary schema grants USAGE and
  CREATE to PUBLIC. The maker owns them.

**The catalog:**
- `pg_class.relpersistence` is `t` for temporary tables, indexes,
  sequences and views; `pg_namespace` has the session's `pg_temp_N` (and
  `information_schema.schemata`); `pg_tables`, `pg_indexes`,
  `pg_sequences` and `information_schema.columns` list them in it;
  `information_schema.tables.table_type` is `LOCAL TEMPORARY`.
- `pg_my_temp_schema()` (0 before the session has one),
  `pg_is_other_temp_schema(oid)`, `'pg_temp.t'::regclass`.
- A permanent relation a temporary one hides is shown qualified
  (`public.t`), and `pg_table_is_visible` is false for it, as in
  PostgreSQL. `current_schema()` is not the temporary schema.
- psql's `\dt`, `\d`, `\d t`, `\dv`, `\ds` and `\di` show them as
  PostgreSQL's psql does (`pg_temp_N | t | table`, `Table "pg_temp_N.t"`,
  `nextval('t_id_seq'::regclass)`).

**When they go:** at `Session.close` (the wire calls it when the client
says goodbye or the connection drops; tried again on a serialization
failure), at DISCARD TEMP and ALL, and at the next start. `dropTempIn`
drops a schema's views, then its tables (their foreign keys, indexes,
sequences and grants with them), then its other sequences.

**Differences from PostgreSQL:**
- temporary objects are logged and durable until dropped (above);
- other sessions' temporary tables are not in `pg_class` or
  `pg_namespace` here (PostgreSQL lists them), so
  `pg_is_other_temp_schema` is always false; nor is `pg_toast_temp_N`;
- another session's temporary table cannot be dropped;
- no NOTICE for a view made temporary, no WARNING for GLOBAL;
- ON COMMIT DELETE ROWS empties a table only when it holds rows, and only
  at the commit of a transaction that wrote; its kept plans are then made
  again (its trees are new);
- `DISCARD ALL` does not end SET ROLE, nor DEALLOCATE the wire's prepared
  statements; DISCARD SEQUENCES keeps currval.

**Tests:**
- `exec_temp`: 150 statements generated from PostgreSQL 18 by `gen_pg.py
  temp` (seed 96), all the same. They cover a temporary table hiding a
  permanent one (reads, writes, `public.` and `pg_temp.` names, the
  catalog, regclass, visibility); keys, defaults, serial, identity, CHECK,
  UNIQUE, expression and partial indexes; LOCAL and GLOBAL; a keyless one;
  ON COMMIT each way, with COMMIT and ROLLBACK, in and out of blocks;
  CREATE TEMP TABLE AS, SELECT INTO TEMP, IF NOT EXISTS; sequences; views,
  and a view made temporary; `pg_temp.t`; the foreign keys refused and one
  allowed with its CASCADE; ALTER; SET SCHEMA refused; READ ONLY blocks;
  savepoints; DISCARD TEMP in and out of a block, DISCARD ALL; the errors.
- `exec_tempsessions`, sessions in tasks: two sessions' tables of one
  name; another's refused; `pg_class` per session; close dropping them
  (and freeing their trees); the contention test above, sequential (a
  block of B's around A's temporary DDL commits, its kept plan is not made
  again, `Store.changes` does not move; the same block with A's permanent
  CREATE TABLE fails, the control) and concurrent; a session's own plan
  made again after its temporary DDL and after its ROLLBACK.
- `exec_tempcrash`: 20 restarts on the simulated disk, after a crash or a
  stop with the session open. Each time the trees are the permanent
  ones', `pg_temp_1.t` is not there, and the new session 1 makes the same
  objects again.
- Caught: the crash test found a temporary sequence left after a restart
  (`allSeqs` of one schema went round it); the contention test, with each
  of the two protections taken out, fails as measured above. Checked by
  hand: a replica refusing and not seeing them, `\d` against psql, the
  wire's kept descriptions after DROP and CREATE of a temporary table.
- The whole lexdb suite passes, 92 tests.

**Not done:**
- unlogged storage for temporary (or UNLOGGED) tables;
- `CREATE TEMP TABLE ... (LIKE t)`, `WITH (...)`, `TABLESPACE`;
- temporary types and functions.

### 9.97 psql's \d+: sizes, pg_language, pg_available_extensions

The user's report: `\d+` failed. psql's listings with `+` (`\d+`, `\dt+`,
`\di+`, `\dv+`, `\ds+`, `\l+`) call `pg_size_pretty` on the size
functions. `\df+` reads `pg_language`, and `\dx` reads
`pg_available_extensions()` in FROM. `\d+ t` on one relation already worked.

**Real sizes, not zeros.** The size functions answered 0 (9.80), so `\dt+`
would have said "0 bytes" for every table.
- `lexdb_store.treePages(tree)` counts the pages of a tree and of its
  companion (large values), as the latest commit has them.
  - It reads the interior nodes only, loading those not in the cache. The
    leaves under the lowest interior level are counted from their parents.
  - The height is the leftmost path's, since a B+tree's leaves are all at
    one depth. On a replica it gives 0.
- The bound catalog (9.80) has a line per table, index and sequence with
  its trees (`z`), so the functions find them by OID.
  - `pg_relation_size(rel [, fork])`: the relation's own tree. Another
    fork is 0.
  - `pg_table_size`: the table's tree, its rows and their large values.
  - `pg_indexes_size`: its indexes' trees.
  - `pg_total_relation_size`: both.
- Bytes are pages × 4096, lexdb's page size.
- **Other relations:**
  - a sequence is 8192, PostgreSQL's one page;
  - a view or catalog relation is 0;
  - an OID that is no relation is NULL;
  - a name given as text is read as a regclass (42P01 if none).
- **A primary key's index (`t_pkey`) is 0 bytes:** in lexdb it is the
  table's tree itself, counted in the table's size.
- **`pg_database_size(name | oid)`** is every tree's pages (`Store.trees`).
  The data file's length would count freed pages, and miss rows still only
  in the log. Another database name is 3D000.
- **`pg_size_pretty(bigint | numeric)`** is PostgreSQL's (dbsize.c):
  - bytes below 10240;
  - then kB, MB, GB, TB and PB, each used below 20480 of itself;
  - halves rounded away from zero, negatives the same.
  - A numeric is taken as a bigint. PostgreSQL's numeric form reaches past
    8192 PB, and its untyped integer call is ambiguous (42725), which lexdb
    takes as bigint.
- **`pg_language`** has PostgreSQL's three built-in languages (internal, c,
  sql). lexdb runs none of them, and `pg_proc` has no rows.
- **`pg_available_extensions()`** in FROM gives no rows.

**Checked:** `\d+ \dt+ \di+ \dv+ \ds+ \l+ \df+ \dx \dx+ \dn+` and `\d+ t` all
run. A table of 50,000 rows of 100 bytes showed 6096 kB, and its text
index 11 MB.

**Tests:** `exec_psqlplus`, 18 statements generated from PostgreSQL 18 by
`gen_pg.py psqlplus`, all the same. They cover:
- `pg_size_pretty` at each unit's edges, negatives and the bigint ends;
- the size functions' signs, NULLs and zeros (a view, an `init` fork, no
  relation);
- a sequence's 8192;
- the errors;
- `pg_database_size`;
- `pg_language`;
- `pg_available_extensions` in a join.

Sizes themselves differ from PostgreSQL's (4 kB pages, B+trees), so the
test compares them only with zero and with each other.

### 9.98 SELECT ... WAIT n SECONDS: a SELECT that waits for an event stream's rows

The user's design, `design/lexdb-events.md`: an event stream is a table,
and a consumer reads the rows after its cursor with a SELECT that waits
for them. Its first version is built. The spelling was SQL Server Service
Broker's `WAITFOR (SELECT ...), TIMEOUT ms`; since 2026-11-14 it is a
suffix clause with a unit (9.128):

```sql
SELECT seq, payload FROM events WHERE seq > $1 ORDER BY seq LIMIT 100 WAIT 30 SECONDS;
```

**The statement.**
- The parser reads `SELECT ... WAIT n unit` (9.128) into an ordinary
  S_SELECT with `Stmt.waitFor` set, `waitMs` (the count's expression) and
  `waitMul` (the unit in milliseconds).
  So Describe, the plan cache, the row description and T-SQL's batches
  take it as a SELECT.
- The count may be a parameter (typed bigint). A NULL, a missing count
  (T-SQL's alias without TIMEOUT), or a wait over 60 s is capped at 60 s
  (`WAITFOR_CAP_MS`).

**The one query it runs (`waitShape`), else 0A000:**
- one ordinary table: not a view, a catalog relation or a temporary table;
- `ORDER BY c` ascending, c the cursor, and a LIMIT (or T-SQL's TOP);
- in WHERE, `c > v` (or `>=`, or written the other way round), v a
  literal or a parameter, cast or not;
- an index, or the primary key, that begins with columns WHERE gives with
  `k = v` (any order, or none), then c;
- every other condition in WHERE is a **filter**, read on the row alone:
  - an equality the index does not hold, `OR`, `LIKE`, functions, and so on;
  - one table and no subqueries, so a filter reads nothing else;
  - no `nextval`, `setval`, `currval`, `set_config` or `current_setting`
    (they change things, or are marked with those that do);
- no aggregates, grouping, DISTINCT, windows, subqueries, OFFSET, WITH
  TIES or locking clause.

**Filters cost what they skip.** The rows after the cursor that fail a
filter are read again at every wake, since the client's cursor cannot pass
rows it never saw. An equality the index begins with costs nothing: `(subject,
seq)` with `subject = 'x'` reads only x's rows. So a filter on an index's
prefix suits a selective subscription, and a filter outside it suits one
most rows pass. A filter on a column others change is checked at commit
like any read (below).

Why it is enforced:
- Its reads are checked at commit except past the last key read (below).
  That gap is sound only for rows after a cursor that producers add to.
- An aggregate always gives a row, so it would never wait.
- Every waiter's query runs again at every flush, on the one SQL thread.

**The wait (`Session.waitForRun`).**
1. Run the SELECT on a snapshot. If it gives rows, or its time is up,
   return them.
2. Else let the snapshot go and wait for a flush past it:
   `Store.waitDurable(seq, ms)`, where seq is the snapshot's commit
   (`Txn.snapshotSeq`).
3. Then run again on a new snapshot. At the timeout, run one last time
   and return its rows or none.

How the wake works:
- Snapshots read as of `durableSeq` (9.16), which only the log writer's
  flush advances. So the waiters are woken there, with `waitChange`'s
  (`Db.changeWake`), and a woken waiter's snapshot shows what woke it.
  It shows nothing not yet flushed.
- The check of `durableSeq` against seq and the promise's place are taken
  in one `Shared.with`, which cannot park, so no flush comes between them.
- The waiters are `Db.durWaits`, each with an id. A wait that times out
  takes its own out again, so an idle store gathers none
  (`Store.durWaiting`). `close` and `fail` wake them.
- A timer that ends a little early is waited on again, so TIMEOUT is never
  short.

**In a transaction block** it must be the first statement (else 0A000).
`Session.fresh` is set by BEGIN and cleared by any statement but SAVEPOINT
and RELEASE. ROLLBACK TO a savepoint taken while it was set sets it again,
so a WAITFOR that failed (T-SQL runs each statement under a savepoint)
can be run again.
- Its block's snapshot, taken at BEGIN, is taken again for each run
  (`Store.renewSnapshot`), with now(). So the block begins when the wait
  ends, and `BEGIN READ ONLY` sees the rows that woke it.
- While it waits, the snapshot is let go (`Store.releaseSnapshot`): it
  pins no old versions and cannot be cancelled (72000). It is taken again
  right after the wait, before any error is returned, so the block never
  goes on without one. Each renewal drops the reads of the run before.
- **Its reads are checked, but with an open end** (`Txn.openEnd`).
  - A scan that reaches the end of its range (the tree's, or the `to` it
    asked for) notes its read only up to the last key it read, not to the
    end (`scanIn`, `scanLeaves`).
  - Without that, a consumer that read to the stream's end would fail its
    commit (40001) at any producer's commit after its snapshot: almost
    always under steady production. The test shows a plain SELECT doing so.
  - Every row it read, returned or skipped by a filter, is checked, and so
    are the gaps between them. So:
    - two workers taking the same row by a status column: one fails (40001);
    - a row its filter skipped, changed by another, fails it;
    - an event inserted between rows it read (a sequence given out of
      order) fails it, and the retry sees the event.
  - Only rows added past the last key read go unchecked, as a consumer that
    read before them. That is the append the wait is for.
  - The parameters' types reach the run, as a SELECT's (`waitForRun` takes
    `ptypes`).
- The query's shape is checked on each run's snapshot, so a table dropped
  and made again while it waited is checked again.

**Limits.**
- `statement_timeout` ends a wait (57014): the wait is to the earlier of
  the two.
- The connection is not read while it waits, so a client gone, or a
  CancelRequest, is seen only when the wait ends. The cap bounds that.
- A cancelled task (the server stopping) ends it with 57014.
- **Refused:**
  - on a replica, which flushes nothing of its own (0A000);
  - with a locking clause, which reads live data rather than a snapshot.
- An autocommit WAITFOR whose snapshot was cancelled (72000) runs again,
  as a SELECT does.
- Not done (`lexdb-events.md`):
  - sequence numbers given at commit (a counter row is the way now);
  - a keyed wake-one;
  - a wake from a replica's follower.

**Tests:** `exec_waitfor`, with sessions in tasks of their own:
- rows at once; an empty result after the full timeout;
- woken by a commit within a second, and not by a rollback;
- three waiters woken by one commit;
- a consumer's block committing while producers commit, where the same
  block with a plain SELECT fails with 40001;
- two workers moving one offset by compare-and-set: one updates, the other
  updates no row;
- the refusals; `statement_timeout`;
- a READ ONLY block seeing what woke it;
- a partition's cursor; WAIT and the cursor as parameters;
- after the review:
  - two workers updating the row both read: one commits, one gets 40001;
  - a row the filter skipped, changed by another session: 40001;
  - a WAITFOR timed out after a savepoint, then ROLLBACK TO: the block's
    count is stable while another session inserts, and a WAITFOR runs
    again;
  - the client's parameter types kept (int4 stays 23);
  - `AS e(a, b, c)` refused; `seq > -1` taken;
  - timed-out waits leave no waiters behind;
  - T-SQL's waiting SELECT in a transaction;
- filters: an equality the index does not hold, `OR` with a function and
  `LIKE`, and an index's prefix with a filter after it. An event failing
  the filter wakes the waiter, which waits on for one that passes;
- four producers numbering 40 events from a counter row, read by a
  consumer as they commit: in order, with no gaps;
- T-SQL's `SELECT TOP 2 ... WAIT 1000 MILLISECONDS`;
- (9.128) each unit, a parameter, `wait` as a name, the errors: in `exec_waitfor`, `tns_wait` and `tds_wait`.

Over psql, a waiter returned within 5 ms of the insert that woke it.

### 9.99 Rows streamed: SELECT to the client, INSERT ... SELECT, generate_series

The user's report: a table of two columns (an integer, and `'ABC' ||` it),
1M rows by `INSERT ... SELECT ... FROM generate_series`. 31 MB on disk, but
the server's RSS went to 665 MB, and `LEXDB_CACHE_MB=128` did not help.
After a restart, a query of the table took it past 600 MB again.

**What it was.** Measured at 200k rows (a fifth, on fresh servers):

| | peak before | peak after |
|---|---|---|
| `count(*)` of `generate_series` | 29 MB | 9 MB |
| a SELECT of 200k rows to psql | 162 MB | 9 MB |
| `INSERT ... SELECT generate_series` | 213 MB | 74 MB |
| COPY FROM of the same rows (unchanged) | 73 MB | 72 MB |
| `SELECT *` of the table after | +140 MB | +0 |

- **Not the cache:** it held 7 to 25 MB, so `LEXDB_CACHE_MB` could not
  help. It bounds the page cache only. Its default is a quarter of the
  machine's memory.
- **A SELECT's whole result was made before it was sent:** about 750 bytes
  a held row, for two small values. Only COPY TO streamed (9.84).
- **INSERT ... SELECT ran its query to the end first:** the same held rows,
  then the transaction's writes (about 176 bytes a row, 9.84) on top.
- **`generate_series` in FROM made all its rows first** (`execSrf` into
  `Mats.vrows`), and `streams` refused a query with a function in FROM.
- **The runtime gives no memory back.** lexdb's native `malloc`
  (`compiler/native/rt.c`) reuses its small blocks but never unmaps them.
  So RSS stays at the highest it has been: after the first 200k-row insert
  (216 MB), two more grew it by 14 and 9 MB. The restart's 600 MB was a
  query of the whole table: a restart with `count(*)` alone took 17 MB.

**SELECT's rows to the client as they are made** (`Session.runRows`,
`runSelTo`):
- A row sink is a parameter from `runIn` down to `select`, as COPY TO's
  `out` is: `sink(cols, row, start)`.
  - It is asked first (`start`); false means the caller wants the rows held
    (the T-SQL runner, WAITFOR, the tests' `run`).
  - A query whose rows need anything after the scan (a sort, grouping,
    DISTINCT, a window, OFFSET, a locking clause: `streams`) is held as
    before and returned whole.
  - Otherwise `eachRow` gives each row to the sink, and the result has
    only the columns and the tag.
- The wire (`Wire.runStreamed`) sends RowDescription at the start in the
  simple protocol, then DataRows, flushing every 64 kB.
  - In the extended protocol, Describe's columns are checked at the start;
    if they differ, the rows are held and Execute refuses them, as before.
  - Execute's row limit was already ignored (all rows sent), so nothing
    changes for clients that set one.
  - The session is moved out of the Wire while it runs, as for COPY TO.
- **An error after rows went out** is an ErrorResponse after them, as in
  PostgreSQL.
- An autocommit SELECT whose snapshot is cancelled (72000) is not run again
  once rows were sent. A sink giving false (the client gone) ends the
  statement (08006).

**INSERT ... SELECT inserts each row as the query gives it** (`eachRow`
into `insertSelRow`).
- The row callbacks (`emit` in `runQuery`, `eachRow`'s) now receive the
  transaction, so the insert can write through it while the query reads.
  The query's scan is between batches when a row is given (rows are fetched
  in batches), so the transaction is free then.
- A query that reads the table it inserts into (in FROM, a view over it, a
  subquery or a set operation's branch: `stmtReads`) runs to its end first,
  as before, so it never reads its own rows.

**An integer `generate_series` that a query reads first is made as it is
read** (`lazySeries`, `seriesRes`, `runLevel`).
- Its arguments are taken in `prepare`, and the level loop makes the
  values, stepping and stopping as `execSrf` does.
- Not for:
  - other types (numeric, timestamps);
  - a series read by a later level (a hash join holds its rows);
  - a CTE;
  - one whose arguments depend on the row (LATERAL).

**Sending, then made cheaper** (after the user asked about batching the
output). It was batched already: DataRows go into the wire's buffer, which
is written every 64 kB, so 1M rows are a few hundred writes. Timed on 1M
rows to psql (`-A -t` to /dev/null), median of three, with the server's own
CPU time:

| | `SELECT id, code FROM t` | `generate_series` form | peak RSS |
|---|---|---|---|
| before streaming (4afc101b) | 696 ms (600 CPU) | 792 ms (700) | 813 MB |
| streamed | 480 ms (430) | 506 ms (450) | 51 MB |
| and the changes below | 452 ms (400) | 492 ms (440) | 51 MB |

Streaming was most of the gain, in time as well as memory: making 1M rows
whole cost more than sending them. The changes, from a profile
(`LXL_NATIVE_MAP`):
- **A DataRow is written straight into the output** (`Wire.dataRow`).
  - A bigint's digits are written from the value, with no string made
    (`digitsOf`, `addDigits`, by tens).
  - A text is written as it is.
  - Any other value's text is made once. It is kept in an array used again
    for each row, between the pass that sizes the message and the one that
    writes it.
  - Before, there was a string per value and a new array per row.
- **`eachRow` uses one array for each row's values.**
- **`runLevel` no longer makes a `SeqEnv` for the row it only passes on.**
  That was a store handle and a copy of the session's zone, with their
  reference counts, for every row.

What is left is the executor's own cost per row, about 400 ns, the same in
both queries. In the profile:
- decoding the stored row (`decFixed`), 10%;
- the row callbacks (`eachRow`, `tryRow`, `runLevel`);
- reference counting (the `dup` and `drop` glue), about 12%;
- `eval`'s look-up of a column by name (`colIndex`).

The wire's part is now about 15%, so batching the output further cannot
give much. Running the executor a batch of rows at a time could.

**Left as it was:**
- **Held rows are costly:** a sorted query of one integer column still
  holds about 890 bytes a row (178 MB for 200k rows). Each row is two
  arrays (its values and its sort key) in a growing list, plus the sort's
  index arrays. The allocator's size classes do not share freed memory.
  Not changed here.
- **T-SQL over TDS:** results are still held. The reply is one message, and
  the batch's events are gathered before any is sent. Streaming there needs
  the TDS layer to send a reply in parts, and a sink through the T-SQL
  runner.
- **A transaction's writes:** about 176 bytes a row until its commit (9.84).
- **The runtime keeping freed memory:** below.

**Tests:**
- `wire_stream` (new), with `max_statement_mem` at 256 kB, which a held
  result of these sizes is over:
  - 50000 rows by the simple and the extended protocols, all in order;
  - a sorted query still held, so over the limit (53200);
  - a division by zero at row 30000: the error after rows went out, then
    the connection goes on;
  - a prepared statement described then run;
  - rows streamed in a block.
- `exec_srf`:
  - `count(*)` of a 1M-row integer series under the 256 kB limit now
    completes; a numeric series is held and refused;
  - an `INSERT ... SELECT` of 100,000 rows under the limit completes;
  - one reading its own table is held and refused, and a small one of its
    own table works.

The suite passes (107).

### 9.100 The executor's rows a batch at a time, to the output

The user asked to look at batching the executor after 9.99. A query's
rows already went to the client as made, but each went through the
executor's row machinery:
- `tryRow`, which checks the level's conditions again;
- the joined row;
- `runLevel` and `emit`;
- `eval`, which looks up every output column by name;
- an `Env` built per row, copying the store handle and the time zone.

The batches of 9.47 and 9.52 decode and filter a scan a batch at a time,
but they gave kept rows back to `tryRow`, and a scan with no condition did
not batch at all.

**The changes:**
- **Direct rows from a batched scan** (`batchLevel`).
  - **When:** the scanned table is the query's only level, it has no LEFT
    JOIN conditions after, and every condition compiles to the batches'
    form (or there is none).
  - **What:** each kept row goes from the batch into the joined row and
    straight to `emit`.
  - **Counting:** rows read and kept are counted, and the statement's time
    ticked, once a batch, for the rows that went on. EXPLAIN ANALYZE's
    counts are the row path's, a LIMIT's stop included.
  - **Unchanged:** an error in a batch, or a value a batch cannot hold,
    still sends the rest of the scan to the row path.
  - **Also:** scans with no condition now batch (EXPLAIN ANALYZE shows
    "batches N").
- **`generate_series` straight to `emit`:** an integer series that is the
  query's only level, with no condition and no ordinality (9.99's lazy
  series).
- **Output columns found once** (`eachRow`): an output that is a column is
  copied from its place in the row, found once, not by `eval` by name per
  row. When every output is a column, no `Env` is made per row.
- **An integer's text** in a DataRow is made by the runtime's conversion.
  It beat writing its digits a byte at a time: 277 against 265 ms below.

**Measured,** 1M rows to psql (`-A -t` to /dev/null), median of three, ms
(server CPU in brackets):

| | `SELECT id, code FROM t` | `generate_series` form |
|---|---|---|
| before streaming (4afc101b) | 696 (600) | 792 (700) |
| streamed (9.99) | 480 (430) | 506 (450) |
| DataRows written straight (9.99) | 452 (400) | 492 (440) |
| these changes | **256 (190)** | **362 (300)** |
| PostgreSQL 18, same machine | 123 | 212 |

So a scan to the client is 2.7 times faster than before streaming, and
about twice PostgreSQL's time.

**What is left** (profile of the table scan):
- the direct loop's per-row work, about 20%: a Val per column, assigned
  into the joined row;
- `Wire.dataRow`, about 13%, and `binary.addU32BE`'s four bytes at a time,
  5%;
- decoding (`bRunInto`), about 10%;
- reference counting, about 10%;
- a new batch's arrays for every batch (`newBatch`), 3.5%.

**Next steps,** if wanted:
- **A sink that takes a batch** (columns, not rows): the wire would write
  DataRows from the batch's columns. That removes the joined row, the Val
  per value and the callback per row.
- **One batch's arrays used again.**
- **Joins and index paths:** they still take the row path for their rows.

**Tests:**
- `exec_srf`: a series straight to the output, with its steps, the end of
  bigint's and of integer's range, a LIMIT stopping it, and an empty one.
- `exec_batch`: its "limit stops" EXPLAIN ANALYZE line is unchanged
  (514 read, 3 kept). Three shapes the aggregate batches leave to the row
  path now batch their scan, with the same results.
- `exec_sub`: one EXPLAIN ANALYZE line shows "batches 1".

The suite passes (107).

### 9.101 A streamed SELECT's rows a batch at a time, to the wire

Step one of the plan that followed the batch-only experiments (a Fable
agent's report, 2026-11-12). There, a prototype writing DataRows from a
batch's columns took a 3-column scan to psql from 366 to 133 ns a row of
server CPU (PostgreSQL 130). This is that prototype done properly: a typed
batch reaches the wire, not a marker row carrying bytes, and every column
type goes, not integers only.

**The sink.** The session's row sink (`Session.runRows`) also takes an
`OutBatch`:
- `sink(cols, row, ob, start)`, where `ob.n > 0` means a batch of rows;
  otherwise it is one row, or the first call.
- **An `OutBatch`** holds the scanned batch's own columns (moved, not
  copied), the chosen rows' places, and per output:
  - its kind: an integer, a boolean, or a value of any other type;
  - its source: a column of the batch, or the values of an expression
    evaluated over the batch.
- **The wire** (`Wire.dataBatch`) writes a batch's DataRows into one
  buffer, then adds it to the output once:
  - integers' digits two at a time;
  - booleans as `t` or `f`;
  - texts as they are;
  - other values through `textOut`, as `dataRow` does, a timestamptz in
    the session's zone included.

**When** (`outPlan`):
- the SELECT streams (9.99);
- its first table is scanned in batches;
- every condition compiles to the batches' form;
- every output is a column, of any type, or an integer or boolean
  expression the batches evaluate.

**How** (`eachOut`):
- **Order:** the rows are chosen by the conditions, then the expressions
  are evaluated, before any row of the batch is given.
- **Errors:** an error in an expression sends the batch, and the rest of
  that scan, to the row path. Its rows go to the sink one at a time, and
  the error comes only if the row path reaches its row (as 9.52 does for
  conditions).
- **LIMIT** is applied inside the batch.
- **Counts:** EXPLAIN ANALYZE's counts are the row path's.

Lexell would not let the row closure and the batch closure share a count
(two closures may not hold the same variable mutably in one call). So
`eachOut` pulls the batches itself, and calls the row path (`tryRow`) for
a fallen-back scan with a closure of its own. A sink that finds the client
gone gives 08006 at once, rather than setting a flag.

**Also:**
- `bLevelPlan`: the batch plan of a first table, now shared by
  `batchLevel` and `outPlan`.
- `bChoose`: a batch's rows that every condition holds for.

**Tests:**
- **`wire_batchout`:** over the wire, batches on and off give the same
  text for every value of a table of every type (integers of each width,
  boolean, text, numeric, timestamptz in Asia/Kolkata and in UTC, date,
  float8, varchar, NULLs in each). It also covers expressions, LIMITs
  across a batch's end, a text condition, a key range, a concatenation
  (row path), and an error at row 2,500 (22012 both ways, the session
  usable after).
- **Differential runs, outside the suite:** 1,600 random queries over a
  5,000-row table of 11 types, four seeds (one in Asia/Kolkata), with the
  same output on and off, errors included. An instrumented build showed
  360 of 400 queries taking `eachOut`. 122 of those runs fell back to the
  row path, for errors.

### 9.102 Joins over batches, keys of any type

Step two. The Fable agent's prototype batched one shape only: a hash join
on a unique integer key, under an aggregate (920 to 56 ms of CPU, against
PostgreSQL's 90). The user asked for the other types too, text keys first.
This is the general form.

**What runs** (`bJoinPlan`):
- **Joins:** every table after the first is a hash join, INNER (or a cross
  join with a hash key) or LEFT.
- **Keys:** one or more columns, of any type: integer, text, numeric,
  date, varchar, boolean.
- **Shared keys:** many rows of the joined table may share a key.
- **Tables:** a table, or a subquery's or a CTE's rows.
- **Compiled:** the key's values, each join's conditions and a LEFT
  JOIN's WHERE conjuncts all compile to the batches' form.
- **Not:** RIGHT or FULL joins, LATERAL, or a table read per row (a key
  lookup per row) leave the query to the row path.

**How** (`bJoinAll`, `bProbe`):
- **The first table's chosen rows** are gathered into a joined batch,
  whose columns are the query's.
- **Then, per table:**
  1. **The keys:** each row's key is looked up in the table's hash. That
     is the row path's own hash (`Mats.keys`), built with the same key
     encoding, so a text, a numeric, several columns or a collation key
     match exactly as they do in the row path.
  2. **One integer key** under no collation gets a map of its own (an
     integer to a bucket), built once.
  3. **The matches** are listed in the row path's order: by the batch's
     row, then the bucket's rows in turn.
  4. **The columns:** the matches' columns are gathered from the table's
     rows, which are held as columns, converted once per query.
  5. **The join's conditions** run over the candidates.
  6. **A LEFT JOIN** adds its NULL row for a batch row with no match,
     then runs its WHERE conjuncts.
- **Counts:** probes, rows read, joined and NULL rows are counted as the
  row path counts them. `exec_join`'s and `exec_with`'s EXPLAIN ANALYZE
  lines are unchanged, but for "batches N" on the first table.
- **Errors:** a key or a condition giving an error on a row of the batch
  sends the batch to the row path (from the batch's start), as for the
  first table's conditions.

**The batch compiler gained:**
- **`base`:** where the batch's columns start in the query's, 0 for a
  joined batch. It also fixes a latent slip: `bValCmpOf` read the type of
  the batch's column number, not the query's, when the first table was
  not FROM's first.
- **`VCmp`:** two columns compared, one at least of values, as `eval`
  compares them. A join's own condition `f.tx = d.lab` needs it. It is not
  used for a date or time against another kind (`eval` compares those in
  the session's zone).

**Who uses the joined batches:**
- **`batchLevel`:** each joined row straight to `emit`. Sorts, DISTINCT,
  windows and set operations, which take their rows from `emit`, get
  joined rows without `tryRow` or `runLevel`.
- **`eachOut`:** a streamed join's rows to the wire as OutBatches.
- **`batchGroups`:** GROUP BY and aggregates over the joined batches; its
  columns are the query's.

**Tests:**
- **`exec_batchjoin`:** 300 random joins with batches off and on, the
  same results, errors included. They cover:
  - keys: an integer (unique, and shared), a text, a numeric, a date, a
    varchar, two columns, an expression;
  - INNER and LEFT joins, and a third table;
  - rows out, sorted, and grouped;
  - conditions comparing two columns of values, and dividing by zero;
  - 100 more inside a transaction with its own writes.

  186 of the 300 ran their joins over batches. The others are mostly key
  lookups per row, which the planner chose. Also checked: the counts of a
  LEFT JOIN on a text are the row path's, and a LIMIT reached before a
  join condition's error gives the rows, not the error.
- **`exec_join`, `exec_with`:** "batches N" added to three EXPLAIN ANALYZE
  lines.
- **Differential runs, outside the suite:** 1,200 random join queries
  (four seeds, one in America/New_York) over tables of 5,000, 300 and 40
  rows, the same output on and off.
  - An instrumented build counted the joined batches per consumer:
    `batchLevel` 875 (the EXPLAIN pass included), `eachOut` 465 and
    `batchGroups` 400.
  - Probes: 290 by the integer map, 1,812 by the general key.
  - 42 batches fell back, for errors.

**Made faster after the first measurement:**
- **One text key** (a text or varchar column under no collation, its value
  a text or varchar column's) gets its own map, from the text to a
  bucket. That replaces `keyVal`, `coerce` and the key's encoding per row.
- **Only the columns used are gathered** (`jpFinish`). Each table's
  candidates get the columns its conditions use, plus those used after it
  (the outputs, the aggregates, or every column for `emit`). A column
  nothing after uses is not copied from batch to batch, so its value is
  not counted up and down.
- **Inner joins where every candidate joins:** the candidates are the
  result, with no second gather.
- **Conditions the hash has already applied are not run again:**
  - those on the joined table's own columns (`materialize` kept only the
    rows they hold for);
  - with a key in its own map (integer or text), the key's equality.
- **GROUP BY one text or varchar column** (in `batchGroups`, joined or
  not) groups by the text, not by its encoded key.

**Measured.** The tables are `w` (1M rows: id, 3 integers, 3 texts,
numeric, boolean; an index on `b`), `d` (1,000 rows), `t` (1M rows), and
`cr` (20 cities, text, not a key: `cr.city = w.city` is a text-keyed hash
join). Each query went to psql (`-A -t`, to /dev/null), median of three,
wall ms with server CPU ms in brackets. PostgreSQL 18.6 was on the same
machine with `shared_buffers=1GB`; its CPU is counted in 10 ms steps.

| query | rows | before (c66474b0) | now | PG one core | PG parallel |
|---|---|---|---|---|---|
| `select id, code from t` | 1M | 256 (200) | 150 (95) | 141 (90) | 142 (80) |
| `select id, b, name from w` | 1M | 446 (364) | 216 (132) | 212 (120) | 211 (130) |
| `select * from w` | 1M | 1041 (783) | 745 (489) | 524 (250) | 519 (250) |
| `... where a < 10` | 103k | 116 (103) | 91 (78) | 59 (50) | 59 (50) |
| `select id, a + b, c % 1000 from w` | 1M | 632 (550) | 199 (117) | 212 (120) | 214 (130) |
| pk range | 100k | 51 (38) | 28 (16) | 31 (20) | 31 (20) |
| hash join (int), count and sum | 1 | 910 (904) | 57 (53) | 97 (110) | 43 (110) |
| hash join (int), rows | 103k | 595 (584) | 63 (53) | 64 (60) | 64 (60) |
| hash join (int), rows sorted | 103k | 933 (919) | 389 (378) | 109 (100) | 60 (120) |
| hash join (text), count and sum | 1 | 795 (788) | 117 (112) | 86 (80) | 39 (100) |
| hash join (text), rows | 150k | 644 (630) | 128 (116) | 87 (80) | 86 (80) |
| hash join (text), GROUP BY text | 13 | 1107 (1097) | 210 (205) | 163 (160) | 65 (180) |
| LEFT JOIN, key lookup per row | 200k | 319 (304) | 318 (303) | 55 (40) | 56 (40) |
| join, key lookup per row, count | 1 | 1594 (1584) | 1590 (1580) | 78 (70) | 37 (90) |

So, on one core:
- **At or under PostgreSQL's time:**
  - narrow scans to the client;
  - integer expressions;
  - a key range;
  - an integer-keyed hash join, rows or aggregate (half PostgreSQL's
    CPU).
- **About 1.4 times PostgreSQL's time:** a text-keyed hash join.
- **Still behind:**
  - a wide row (`select *`, numeric's text and a value per text): 2 times;
  - a selective filter (every column decoded before it): 1.5 times;
  - a sort of the joined rows (the sort itself, not batched): 3.7 times;
  - key lookups per row: 6 to 20 times. The planner chose them; they are
    not batched.

GROUP BY a text alone, `select city, count(*), avg(price) from w group
by city`: 252 ms of CPU before (the agent's figure), 188 now, against
PostgreSQL's 130.

**Next:**
- **Key lookups per row** (`f.x = d.k` against d's primary key) still take
  the row path; they are the commonest join shape (the last two rows
  above).
  - **A batch of lookups:** it would remove the row machinery and keep
    the store's descent per key.
  - **The optimizer's costs:** batched hash joins are now much cheaper
    than the costs the planner uses for them (optimizer 36). Measured
    costs for batched hash joins would let it choose them more often.
- **Expressions of other types** in outputs and conditions (concatenation,
  `upper`, casts, numeric arithmetic): a batch form of each, or a generic
  per-value adapter.
- **Sort, top-N and DISTINCT** over batches.

The suite passes (109).

### 9.103 Key lookups per row over batches; the planner's hash costs measured again

The user's go-ahead after 9.102's measurements. Two parts:
- **The planner** (lexdb-optimizer.md 41):
  - hash joins' build and probe were measured apart (`calib_batch.lxl`),
    and the constants set again: `HASH_PROBE` 22 to 2, `HASH_BUILD` 22 to
    8;
  - a query with outer joins now costs each table's hash against its
    lookups (`Query.outerReadOnce`), so a LEFT JOIN to a small table is
    hashed.
- **Lookups that stay lookups** run over batches (`bLookup`).

**A lookup over batches.** A table after the first, looked up per row by
its whole primary key (`lookupPath`), is a join level of 9.102, INNER or
LEFT:
- **Not when:** an index's key, a range, an IN list, or a correlated
  value. Not either when reading may stop early: a LIMIT or EXISTS
  (optimizer 19's `stops`). A batch's 1,024 lookups would be made for
  rows never wanted; `exec_joinreview`'s `LIMIT 1` showed it.
- **Per batch, per row:**
  1. its key is made as the row path makes it (`pathScan`: `keyVal`, then
     `encPart`), from the key's values over the batch;
  2. its row is read as `fetch` reads it (`get`, or `getPart` when only
     some columns are used), so it is noted as read the same way;
  3. the row is decoded into columns (`bRowInto`, `bRowOf` for a value
     stored apart), its columns used only.
- **Then** the candidates go through the same tail as a hash's
  (`bJoinTail`): the join's conditions, a LEFT JOIN's NULL rows, its WHERE
  conjuncts.
- **Counts** are the row path's: lookups (one per batch row reaching it),
  rows read, joined, NULL rows.

**Measured** (as 9.102, CPU ms, 1M rows; PostgreSQL 18 on one core in
brackets):
- `w JOIN t ON t.id = w.b`, 1M lookups, count and sum: 1,580 to **585**
  (70). Still lookups: the cap counts every column of `t` (optimizer 41).
  What is left is the store's descent per key: `memcmp`, `Node.lower`,
  `childIndex` and the snapshot's descent, about 40%.
- `w LEFT JOIN d ON d.k = w.a WHERE w.id < 200000`: 303 to **32** (40), by
  the planner's change (`d` hashed).
- The other joins of 9.102's table are unchanged.

**Tests:**
- `exec_batchjoin`: a LEFT JOIN looked up by a primary key has the row
  path's counts. Its batched count is now 206 of 300 (the first scan in
  batches, with a hash join after it).
- `exec_batch`: its join is now batched (4 of 5).
- `exec_joincost`, `exec_joinreview`: the planner's plans as
  optimizer 41 explains.
- **Differential runs, outside the suite:** 1,600 random queries, joins
  and scans, the same output on and off (one seed in America/New_York).

The suite passes (109).

**Next, where the time is now:**
- **The store's descent per key** for lookups: sorted keys per batch, a
  leaf used again for the next key (clustered keys gain; random keys
  barely).
- **The cap's row size** counting the columns used, so that a big table's
  hash is taken where a lookup is dearer.
- **Sort** (the sorted join is 3.7 times PostgreSQL's time), wide rows,
  and selective filters (late materialisation).
- A lookup per row is about 20% slower with batches on than off, before
  9.101 too: not yet explained.

### 9.104 IN and EXISTS as semi-joins

Item 1 of [lexdb-engines.md](lexdb-engines.md). PostgreSQL pulls
`a IN (select k from d where grp = 3)` and a correlated
`EXISTS (select 1 from d where d.k = w.a and d.grp = 3)` up into a hash
semi join (`convert_ANY_sublink_to_join`, `convert_EXISTS_sublink_to_join`):
50 ms each on the 1M-row `w`. lexdb ran the IN through a hashed set on the
row path (470 ms), and the EXISTS per row, memoised, by d's primary key
(602 ms). Neither reached 9.102's batched joins.

**What becomes a semi-join** (`semiJoins`, at the end of `buildQuery`):
- a conjunct of a SELECT's WHERE, at its top level, that is `x IN
  (subquery)` (or `x = ANY (subquery)`) or `EXISTS (subquery)`;
- found in the conditions of a table that is not the nullable side of an
  outer join;
- of one of these forms:
  - **IN, uncorrelated:** hashed on its value; x is the probe. Any
    subquery: it runs once, as before, so a LIMIT, an aggregate, a set
    operation or a volatile function in it means what it meant.
  - **Correlated, hashed by 9.9** (its outer values only in its WHERE's
    equalities `inner = outer`; no LIMIT, aggregate, grouping or set
    operation): hashed on the inner sides, then IN's value. The outer
    sides, in the outer query's terms, are the probe.
  - **Correlated, that 9.9 could not hash because an outer value was a
    lookup's key** (the benchmark's EXISTS on `d.k`): see the planner,
    below.

**Not:**
- NOT IN and NOT EXISTS (NOT IN's NULLs; left where they were);
- a conjunct under OR, in the select list, in ON, HAVING;
- a subquery a path reads its IN values from (`Path.inSub`: `id IN
  (...)` on a key stays a lookup per value);
- UPDATE and DELETE (their target's level is kept as it is).
- **Types:** a key whose two types a hash would compare otherwise than
  `=` and IN do (`semiTypes`) stays as it was. Allowed:
  - integers and numerics by value;
  - text and varchar by their text;
  - boolean, date, timestamp, timestamptz and uuid each with itself.

  Not floats (-0 and 0), intervals ('1 day' and '24 hours'), char(n) (its
  blanks), nor text against an integer (IN parses the text).

**The level.**
- **Place:** a level placed right after the one the conjunct was checked
  at, so a join after it sees only the rows kept.
- **Rows:** its rows are the subquery's, run once before the query
  (`runSemi`, in `prepare`), and hashed by `materialize` with the keys as
  9.9's: `keyPart`, numbers by value. IN's value is under its collation
  kind (L2, resolve's `subKinds`), as `runSub` keys its set.
- **No names:** its columns are named `\0sjN.\0rowidJ`, hidden: not in
  `*`, no name a query can use (`d.k` is still "missing FROM-clause
  entry").
- **The conjunct is taken out of its level's conditions,** and out of
  its hash's filters when that table is read once (`local`). The first
  build missed `local`: `exec_insub`'s join case gave 0 rows for 300.
- **At most once:**
  - **The row path** (`runLevel`) stops at a row's first match.
  - **The batches** (`bProbe`) take a bucket's first row only. The level
    has no conditions, so the first match always joins and the counts
    are the row path's.
  - **Keys:** one integer key or one text key gets its own map, as for a
    table. The rows are keyed by value, so an integer's key is its
    value's.
- **`batchGroups`** now takes a query whose subqueries are all
  semi-joins' (it took none).
- **NULLs:** a NULL x or outer key probes nothing; a NULL inner key or
  value is not in the hash. In a WHERE conjunct, NULL and false both drop
  the row.

**The planner** (lexdb-optimizer.md 42). A correlated EXISTS or IN that
9.9 could not hash, because an outer value was a lookup's key, is
planned a second time:
- **How:** without outer values as keys (`Scope.noRefKeys`, taken by the
  subquery's `buildQuery`: `keyBefore` and `valBefore` refuse them).
  9.9's `hashSub` then takes the equalities out as keys.
- **The choice:** the hashed plan is taken when reading the subquery once
  and probing costs less than a lookup per outer row, by optimizer 41's
  constants and ANALYZE's statistics. Without statistics the plan stays
  per row, as before.
- **Not planned again:**
  - where reading may stop early (a LIMIT);
  - in a transaction whose reads are noted (a whole table's read would
    conflict with every write to it);
  - when the subquery has a subquery of its own, or a function whose
    value changes (`immutable`): once and per row would differ.

**EXPLAIN:**

```
scan w: full scan (rows read 1000000, kept 1000000, batches 977)
semi join d: hash on (k) over rows of subquery 1 (table rows 100 of 100 read, probes 1000000, rows read 103093, joined 103093)
aggregate
subquery 1 (exists): semi join on d.k = w.a, run once (runs 1)
  scan d: full scan (rows read 1000, kept 100, batches 1)
```

With batches off, the same lines but for "batches N".

**Errors.** The subquery runs whole, once:
- **IN uncorrelated and 9.9's hashed ones:** the same as before.
- **Planned again:** any error the per-row runs would raise is raised,
  and also one on a row of the subquery no outer row asked for (as in
  PostgreSQL's hash semi join).
- **Order:** the semi-join comes after its level's other conditions, so
  an error in one of them (`10 / (id - 900)`) may now come where IN
  rejected the row first. SQL leaves the order open, and PostgreSQL also
  applies the semi-join after the scan's filter.
- **EXISTS's select list** is no longer evaluated (`select 1/0`), as in
  PostgreSQL and 9.9.

**Measured** (the user's benchmark, 1M-row `w`, `$S/vec/bench.py`,
server CPU ms, median of three; PostgreSQL 18 on one core; load about
1.5 to 1.9, runs within 1 to 2 ms of each other):

| query | before (9f5f4cb7) | now | PostgreSQL |
|---|---|---|---|
| `count(*) where a in (select k from d where grp = 3)` | 470 | **38** | 50 |
| `count(*) where exists (select 1 from d where d.k = w.a and d.grp = 3)` | 602 | **38** | 50 |
| the IN, 103k rows out | 520 | **57** | 60 |
| `count(*) where city in (select city from cr where big)` | 499 | **101** | 80 |
| the same as EXISTS | 734 | **100** | 80 |
| `w join d ... where exists (select 1 from d d2 where d2.k = w.b and d2.grp = 3)` | 2,350 | **52** | 20 |
| `id in (select k ...)`: a lookup per value, unchanged | 0 | 0 | 10 |
| `id = 5 and exists (... d.k = w.a)`: one row, stays per row | 0 | 0 | 0 |

- **The text key:** it costs what 9.102's text hash join costs (the
  plain join on `cr.city` takes 100 ms too).
- **The join:** PostgreSQL makes d2's 100 keys distinct and reads `w`
  through `w_b`. lexdb places the semi-join after `w`'s scan; it does
  not drive the join from it.

**Tests:**
- **`exec_semijoin`** (new), over 1,800, 200 and 30 rows with NULLs and
  repeated values:
  - **300 random queries against a reference:** the same query with its
    conjunct written `(c) = true`, which is no semi-join. The same rows
    in all 300. 300 ran a semi-join, 162 of them over batches.
  - **300 more with batches off and on,** errors included (division by
    zero inside and outside the subquery): all the same.
  - **60 in a transaction** with its own writes: all the same.
  - **What the queries cover:**
    - IN on an integer, text, numeric, date, varchar, an expression, a
      two-table subquery, DISTINCT with ORDER BY and LIMIT;
    - IN and EXISTS correlated on one key and on two, on the subquery's
      primary key (planned again);
    - NOT IN, NOT EXISTS and OR beside them;
    - rows out, sorted, grouped, a join, a LIMIT.
  - **EXPLAIN ANALYZE's counts** are the same on and off for an IN whose
    values repeat and an EXISTS whose rows do.
  - **Plans:** a semi-join for IN, EXISTS by a primary key, two keys,
    before a join; per row for NOT IN, OR, the select list and one
    pinned row.
  - **Mixed types:** eight queries with mixed types against the
    reference; a float stays per row.
  - **Hidden columns:** `*` and `d.v` do not see the level.
- **Mutations caught:**
  - the row path not stopping at the first match: 56 of 300 differ from
    the reference, 70 on and off, both counts;
  - the batches taking every match: 74, and both counts;
  - `semiTypes` taking any types: the float case.
- **`exec_sub`:** three EXPLAIN lines of 9.9's hashed EXISTS now show the
  semi-join. Their results are unchanged.
- **Against PostgreSQL 18:** 46 queries over tables of 2,000, 150 and 30
  rows, with NULLs and repeats in every column. All give the same output
  in both, with batches on and off, the two division-by-zero errors
  included. 41 ran as semi-joins (not: NOT IN twice, NOT EXISTS, OR, one
  pinned row).

The suite passes (110).

**Not done:**
- **NOT EXISTS and NOT IN as anti-joins.** NOT EXISTS is the easy one;
  NOT IN needs the NULL-aware form.
- **Driving the join from the semi-join's keys** (PostgreSQL's unique-ified
  inner side, then an index).
- **Correlations other than equalities** (`d.v > w.x`).
- **A conjunct in an outer join's ON.**

### 9.105 Sorting by typed keys; ORDER BY, top-N and DISTINCT over batches

Item 2 of lexdb-engines.md. Profiles at 9f5f4cb7 (server CPU, the 1M-row
`w` of 9.102):
- **`select id, b from w order by b`, 4,042 ms:** `ordCmp` and `sortCmp`
  53%, `collections.sortBy` 7%. Each comparison walked the keys and
  compared two values by their kinds.
- **Top-N and DISTINCT, about 400 and 340 ms:** about 31% in
  `batchLevel`'s direct emit, a row of values per scanned row, then
  `execSel`'s closure evaluating the outputs by name (`colIndex`, `eval`).
- **The window query, 946 ms:** a column found by its name per row, a
  sort by a closure over value arrays, values pushed one by one.
- **The sorted join, 506 ms:** 66% in `ordCmp`, mostly `memcmp` of the
  label texts.

**A sort by typed keys** (`SKey`, `skSort`).
- **The keys:** ORDER BY's (or a window's) values are taken into a column
  per key, by type:
  - integers, and the values compared as integers (booleans, dates, times,
    timestamps), as ints with NULL flags;
  - texts as strs with NULL flags;
  - any other values (numerics, floats, intervals) as they are, if all of
    one kind.
- **Texts with few distinct values** (at most 1,024 and an eighth of the
  rows) become their ranks in byte order: integer keys.
- **Integer keys are packed:** the leading integer keys that fit together
  in 62 bits become one unsigned integer per row. Each key's place is its
  value less the column's least (DESC: the greatest less it), and NULL has
  a place of its own at the end it sorts to.
- **A permutation of the rows is sorted,** not the rows:
  - by the packed keys, with a radix sort of 11 bits or fewer a pass
    (stable; a pass whose digit is the same for every row is skipped);
  - then, for the rows equal in those keys (or all rows, when none packs),
    by the other keys: a stable merge sort, insertion sort in runs of 16,
    a merge skipped when its halves are in order already. Its comparator
    `skCmp` is `ordCmp` per type.
- **Rows in order already** cost one pass: the packed keys are checked
  first, and every merge is skipped.

**Its semantics are the old sort's:**
- **Ties keep the rows' order.** `collections.sortBy` was stable, and
  top-N (9.52) and the window's peers rely on it.
- **NULLs** go where `ordCmp` puts them: NULLS FIRST or LAST as given,
  else last ascending and first descending.
- **Collations:** the keys are the values `ordVal` gives (`ciKey`, `padKey`
  under the L2 collation kinds), compared as bytes, as before.
- **Mixed kinds:** a key whose values are of more than one kind is not
  sorted this way (`compare` may not be a total order over them). The
  old comparator sorts the rows instead, so the result is the old one.
- **The reference kept:** with `SET lexdb_batch = off`, `execSel` and
  `winValues` sort as before (`sortBy`, `ordCmp`, `winCmp`).

**ORDER BY, top-N and DISTINCT over batches** (`sortBatches`).
- **When:** a SELECT that sorts or is DISTINCT, with no grouping, window,
  set operation, correlated output, DISTINCT ON, WITH TIES, TOP, locking
  or set-returning function, whose rows a scan in batches makes
  (`outPlan`, 9.101), joins (9.102) included. Its ORDER BY keys must
  compile too (`outPlan`'s new keyed form): an output named by position or
  alias, a column of any type, or an integer or boolean expression. The
  join's columns gathered include the keys'.
- **How:** each batch's chosen rows' outputs and keys go into columns
  (`SortSet`): integers as ints, other values as values. No row is made
  for a row the query does not give.
  - **DISTINCT:** a row is kept if its outputs were not seen: one integer
    output by its integer, one text output by its text (under its
    collation's key), else by `valsKeyIn`'s key, as `execSel` does. With a
    LIMIT and no ORDER BY, the scan stops at the rows wanted, as before.
  - **Top-N** (ORDER BY with LIMIT): a bounded heap of LIMIT + OFFSET
    rows, its root the last of them in the order (by the keys, then the
    scan's). A row is tried in a spare slot: its keys are written, then
    compared with the root once. If the root beats it (or ties: the root
    came first), it is dropped and its outputs are never taken. Else its
    outputs are written and it replaces the root.
  - **The rest:** the rows kept are sorted by `skSort`, the heap's in the
    scan's order first, then cut by OFFSET and LIMIT.
- **To the client:** the rows go to the wire as one OutBatch (9.101) whose
  `idx` is the sorted permutation: no row of values is made at all.
  - `runSelTo` now offers a sorted or DISTINCT SELECT (`sortSinks`) to its
    sink, through `execSelTo`.
  - The sink is asked, once, only when the rows are ready. So an error
    still comes before any RowDescription, as for a held result.
  - A sink that does not want them (Describe's columns differ), and every
    other caller of `execSel` (subqueries, EXPLAIN ANALYZE,
    `Session.exec`), gets them as rows in the Res.
- **Anything the batches cannot do** gives way before a row is given, and
  the counts are put back. `execSel`'s row path then runs the query from
  its start, as before, and gives its error if it reaches it. That covers
  a value a batch cannot hold, an error on a row (a division by zero in an
  output, a key or a condition), an ORDER BY position not in the list, and
  keys of mixed kinds.
- **Counts:** EXPLAIN ANALYZE's are `batchLevel`'s: rows read and kept
  per batch, and where a DISTINCT's LIMIT stops part way through a batch.
- **Memory:** `max_statement_mem` counts the rows kept as `execSel` counts
  them (`rowBytes` of the outputs and the keys). Top-N holds LIMIT +
  OFFSET rows, not 9.52's buffer of twice that, so `exec_limits`' LIMIT 5
  and LIMIT 15000 give what they gave.

**Window functions** (`winValues`).
- **Values by place:** a partition or order expression that is a column
  is read at its place, found once, not by its name per row. Their values
  go into a column per expression.
- **The typed sort:** windows of one partitioning and order share one
  sort.
  - The partition keys come first. An integer-like or a text column is
    its own key; any other, its encoded key (`encIdxPart`), which tells
    partitions apart exactly as the old string did.
  - Then the window's ORDER BY keys, as above.
  - Then the rows' order.
- **Partitions and peer groups** are found on the sorted keys once, as
  breaks in the sorted order. `winPartition` takes those breaks, and the
  order values' first column for RANGE frames.
- **The select list** after the windows reads its column outputs by place
  too.

**Also:**
- `execSel` moves each row into its result instead of copying it value by
  value.
- **Not done:**
  - **ORDER BY through an index's order without a LIMIT** (item 5 of the
    brief). The typed sort took `order by b` to 245 ms of CPU, under
    PostgreSQL's index scan (400), so the planner's costs were left alone.
    `costOrder` (optimizer 32) still prices a sort at rows x ROW_COST x
    log2 rows, which now overstates it.
  - **A window's rows** are still gathered by the row path (`late`): a
    row of every column per scanned row, copied. That is most of what is
    left of the window query (the values' copies about 28% of it).
  - **Top-N still decodes every output column of every row.** The heap
    skips taking a dropped row's outputs, but not decoding them; that
    needs decoding per condition (engines item 4).

**Measured.** Server CPU in ms, median of three, on the 1M-row tables
(PostgreSQL 18 on one core and SQLite from lexdb-engines.md):

| query | rows | before (9f5f4cb7) | now | PostgreSQL, one core | SQLite |
|---|---|---|---|---|---|
| `select id, b from w order by b` | 1M | 4,005 | **224** | 400 (index w_b, no sort) | 152 (index) |
| `select id, b, name from w order by c desc limit 10` | 10 | 395 | **89** | 90 | 42 |
| `w join d ... where d.grp = 3 order by d.label, w.id` | 103k | 498 | **82** | 100 | 1,166 |
| `select distinct city from w` | 20 | 330 | **98** | 100 | 62 |
| `row_number() over (partition by a order by c) ... where a < 20` | 206k | 939 | **300** | 130 | 180 |

Two rounds each of the old and the new build, alternating, three runs a
query (the medians of the two rounds averaged; they were within 5% of
each other). Other agents were compiling on the machine, so single runs
were noisy (the window query from 304 to 369 in one series), but the
rounds agreed.

What is left:
- **The full sort, 224 ms:** the sort itself is about 6% (`radixPerm`,
  two passes, and `skPack`). The wire's `dataBatch` is about 47%: it
  reads the columns in the sorted order, so a cache miss or two a row.
  Then the scan's decoding (10%) and the gathering (`ssKeys`, `ssOuts`,
  `bCell`: 20%).
  - **Sending in pieces** was tried, against one OutBatch's 221 ms of CPU
    and 308 ms wall, five runs each, three rounds interleaved:
    - pieces of 4,096 rows, each piece's columns gathered in the sorted
      order: 240 CPU and 295 wall;
    - the same with 65,536 rows: 259 and 314;
    - one OutBatch whose places change per piece: 262 and 317.

    One OutBatch was kept. Its buffer holds the whole result's DataRows
    (about 20 MB here), still less than the rows of values `Res` held
    before.
- **Top-N:** about half is decoding (`bRunInto`, `fixedVal`); `name` is
  decoded for every row.
- **The window query:** the row path's rows (above), then the windows' own
  work.

Results checked:
- the five queries' outputs are the same as 9f5f4cb7's (by checksum),
  batches on and off;
- the rest of lexdb-engines.md's queries (`qL.txt`) are unchanged in
  time, within noise.

**Checked against PostgreSQL 18.** 48 queries over a 5,000-row table and a
300-row one, texts under COLLATE "C" in PostgreSQL (lexdb's byte order),
ties broken by id. They cover:
- ORDER BY of each type, ASC and DESC, NULLS FIRST and LAST, several
  keys, expressions, positions and aliases;
- LIMIT and OFFSET;
- joins, sorted;
- DISTINCT;
- 13 window queries: ranking, lag and lead, first and last values,
  ntile, sums over ROWS, RANGE and GROUPS frames, partitions of each
  type.

PostgreSQL, lexdb with batches on and with batches off gave the same
output for all 48.

**Tests:**
- **`exec_batchsort`,** new: random queries over a 2,600-row table
  (three batches) joined at times to one of 200, run three ways:
  - batches off: the row path and the old comparator;
  - batches on, the rows held (`Session.exec`);
  - batches on, the rows given to `Session.runRows`' sink, as one
    OutBatch when the batches made them.

  The three must agree, errors included. The queries:
  - 400 committed and 120 in a transaction with its own writes;
  - ORDER BY of one to four keys of every type, a text under a
    case-insensitive collation, expressions, positions, aliases, ASC and
    DESC, NULLS FIRST and LAST, many ties;
  - LIMIT and OFFSET, DISTINCT (alone, sorted, limited), window functions
    of every kind and frame;
  - divisions by zero in outputs, keys and conditions, and an ORDER BY
    position not in the list;
  - 14 fixed queries: DISTINCT and ORDER BY of one collated column and of
    other single columns; a sort of about 30,000 joined rows (the sink
    asked to start once); keys of mixed kinds (integers and numerics,
    from a CASE), which take the old sort.

  Also:
  - 198 of the 400 gave their rows as an OutBatch;
  - a sort's and a top-N's EXPLAIN ANALYZE counts are the row path's;
  - a DISTINCT's LIMIT stopping part way through a batch counts as
    `batchLevel` did;
  - a LIMIT reached before an error gives rows, and a sort that reaches
    the error gives it.
- **Found in review, then tested:** a window whose ORDER BY key is of
  mixed kinds fell back to the old sort after the typed attempt had moved
  the partition values out: the server stopped. The values are copied
  now, and the fixed queries include that window.
- **Planted bugs:** 22 were planted. 16 were caught by the test's first
  version, 3 more once it gained its fixed queries, and 3 change nothing.
  - **Caught:**
    - NULLS FIRST ignored, in the comparator and in the packing;
    - DESC ignored in the packing, and in the comparator;
    - the radix sort's last pass skipped;
    - the merge and the insertion sort unstable;
    - text ranks reversed;
    - the heap's ties broken by the later row;
    - the heap's sift reversed;
    - OFFSET ignored;
    - the key's collation ignored;
    - a window's peers taken from the partition keys;
    - a DISTINCT's LIMIT one row late;
    - its early stop counting the whole batch;
    - an expression's NULLs ignored.
  - **Caught once the fixed queries were added** (the random queries had
    not made these shapes):
    - a single DISTINCT text under its collation, compared as raw text;
    - the sink asked to start for each OutBatch;
    - the window's partition values moved before the fallback (above).
  - **Not caught, as they change nothing:**
    - the heap admitting ties: its comparison includes the scan's order,
      so it never ties;
    - a partition's start not marked as a peer group's: `winPartition`
      starts a group at each partition anyway;
    - texts never ranked: the merge sort compares them.

The suite passes (110). No existing expectation changed.

### 9.106 IS TRUE and IS FALSE never give NULL; IS after IN, LIKE, BETWEEN

Found reviewing 9.104 against PostgreSQL:
- **`NULL IS NOT FALSE` gave NULL** in lexdb; PostgreSQL gives true. The
  parser wrote `x IS TRUE` as `x = true` (and `IS FALSE` as `x = false`),
  which is NULL for a NULL x. Now `x IS TRUE` is
  `NOT (x IS DISTINCT FROM true)`, and `IS NOT TRUE` is
  `x IS DISTINCT FROM true` (the same for FALSE), so neither is ever NULL.
  `IS [NOT] UNKNOWN` is added, as `IS [NOT] NULL`.
- **`x IN (...) IS NOT FALSE` was a syntax error.** `IS` was parsed only
  where no comparison, IN, LIKE or BETWEEN had been. It now binds more
  loosely than those, as PostgreSQL's grammar has it: `x = y IS TRUE` is
  `(x = y) IS TRUE`. `cmpExpr` parses the comparison (`cmpExpr0`), then
  any number of `IS` tests (`isTail`).

Tests: `exec_ops` has six queries, checked against PostgreSQL 18: the four
NULL cases, UNKNOWN, and IS after a comparison, IN, LIKE and BETWEEN. The
suite passes (110).

### 9.107 Indexes in batches: read alone, their rows and lookups in key order

Item 3 of [lexdb-engines.md](lexdb-engines.md). At 78731801:
- the executor read a table's row for every index entry, even when the
  entry held every column the query used;
- batched lookups (9.103, `bLookup`) descended the tree from its root for
  every key: about 40% of `w JOIN t ON t.id = w.b` (`memcmp`,
  `Node.lower`, `childIndex`, the snapshot's descent);
- an index path never ran in batches (`bLevelPlan` refused it);
- `ORDER BY` over a whole index was read through it only with a LIMIT.

PostgreSQL merges two index-only scans for the join (80 ms); SQLite reads
the covering index `w_b` and looks `t` up by rowid in key order (29 ms).

**An index read alone** (index-only).
- **When** (`ixCovers`): a SELECT's level whose columns are narrowed
  (9.31), not locking its rows, and whose index's entries hold every
  column it uses: the index's columns, then the primary key's, which
  every entry's key ends with.
- **Read back:** integers of each width, booleans, texts and varchars
  under no collation, dates, times, timestamps, uuids and byteas
  (`idCode`). Not:
  - a text under a collation (its key is the collation's: `ciKey`);
  - a numeric (its key drops the scale);
  - a float (-0 and 0 share a key);
  - an interval;
  - an expression's value (9.89).

  Such an index is read with its rows.
- **How:**
  - **Batches** (`fillIdxOnly`): the entries' keys are decoded into the
    batch's columns (`bIdxInto`, `IdxDec`): forward from the leaves in
    place (`scanLeaves`), copied where the transaction has written the
    range (`scan` merges its writes, as `fetchRaw` does for scans), and
    backward copied (`scanBack`).
  - **The row path:** `fetch` decodes them too (`idxRow`).
  - **So:** batches on and off read the same entries, in the same order.
- **EXPLAIN** says ", index only".
- **Never switched to a scan** (optimizer 19): its entries cost no more
  than the scan's rows.
- **Reads noted** (serializable): the index's range, and no row. The
  entries are versioned with the store, so what they hold is what the
  rows held as of the read. Another transaction's write that could change
  the result writes an entry in the range: an insert, a delete, a change
  of an indexed column. Such a write conflicts, as a row read would. A
  change to another column cannot change the result. The batches note
  each leaf's whole range (`scanLeaves`), as for scans: a wider read.

**The store's `getMany`** (new; no other store function changed).
- **What:** many keys looked up in turn. It gives what that many
  `get` (or `getPart`) calls give, and notes the reads as they note them,
  in the same order: the live tree's widening included, and the
  transaction's own writes first.
- **How:** the lock is taken once for as many keys as it can. The path to
  the last key's leaf is kept, each node with the key range it holds
  (`Finger`). The next key goes up to the lowest node whose range holds
  it, then down: on the same leaf, nothing above it is read.
- **Interrupted:** by a node to load, and by a value stored apart (read
  whole before the next key, as `get` does).
- **The replica's reads** go key by key.

**An index's range with its rows, in batches** (`fillIdxRows`).
- **The keys:** a batch of entries, then their primary keys (the entries'
  values, as `fetch` reads them), sorted (`sortKeysPerm`: keys of 8
  bytes, an integer key's, by `radixPerm`; others by comparison).
- **The rows** are read by `getMany`, and each is put at its entry's
  place: the batch keeps the index's order, so the rows come out as the
  row path gives them. That is a bitmap heap scan's reading without its
  change of order.
- **With reads noted** (a block that writes, a live transaction), the
  rows are read in the index's order, as the row path's `get`s are: the
  same reads, noted in the same order within a batch.
- **Not where reading may stop early** (a LIMIT, `Level.stops`): 1,024
  rows would be read for the few wanted. An index read alone does batch
  there: its entries cost little.
- **A short range the switch has counted** (at most a batch) is read from
  the keys the count kept (`IxRead.byKeys`), not again, as the row path
  does.

**Lookups per row by a primary key** (`bLookup`, 9.103).
- **The batch's keys** are made first, then read by `getMany`.
- **Unless the reads are noted:**
  - they are read in key order (`sortKeysPerm`; nothing to do when they
    come in order);
  - a key repeated is read once, its row given to each of its batch rows.
- **With reads noted:** each key is read in the batch's order, as the row
  path reads it.
- **One integer key** of an integer column is encoded directly: a value
  out of the column's range finds nothing, as `keyVal` gives it. That
  replaced `keyVal`, `coerce` and their values' copies (about a quarter
  of the join's profile): the join went from 218 to 102 ms with it.

**The planner.**
- **Lookups in key order** (`orderLookups`, after `narrow`). Its
  conditions:
  - the first table is scanned whole;
  - a later table is looked up per row by its primary key, whose first
    column's value is a column of the first table;
  - an unfiltered index leading with that column holds every column the
    first table uses.

  Then the first table is read through that index, alone, so the lookups'
  keys come in order. Not with a LIMIT and no sort (the rows it gives
  would change), nor where the path was chosen for an order.
- **ORDER BY over a whole index that holds the columns** is read in its
  order, not sorted (`planSelect`). Without a LIMIT too, since no row is
  read by key. An index that does not hold them still is not: its rows at
  16 a row (below) cost more than the sort.
- **The index-to-scan switch** (optimizer 19, 38) is decided once a run
  (`firstSwitch`, `Run.sw`), by the batches (`bLevelPlan`, `batchGroups`)
  or the row path, whichever reads first. The other uses it.
  - **The cost mode's ratio is now 16:** an index range's entry with its
    row in batches against a scanned row in batches (`calib_index.lxl`).
    It was 45/12 when both were read row by row.
  - **So a range of over 1/16 of the table is scanned in batches.** That
    is cheaper than any reading of the index with rows:
    `count(*), sum(c) where b < 10000` (10%) costs 54 ms scanned,
    92 ms by the index's rows in key order.
  - **With batches off,** such a scan is read row by row, and is slower
    than the index would have been. The plans assume batches, as
    optimizer 41's do: batches on and off take the same path.
- **The first table's index way** costs 16 a row in the join order
  (`COST_IX_ROW`), where it was 45. Optimizer 43 has the details.

**Measured** (the user's benchmark, 1M-row `w` and `t`, `$S/vec/bench.py`,
server CPU ms, median of five; base 78731801 and this build run
alternately, two rounds; other agents' load was 2.7 to 3.9, so the base's
times were higher than the 9.105 figures; earlier, at load 1, it gave
226, 575, 170, 2, 158 and 597):

| query | before | now | PostgreSQL, one core | SQLite |
|---|---|---|---|---|
| `select count(*), sum(t.id) from w join t on t.id = w.b` | 641 to 690 | **101 to 102** | 80 | 29 |
| `select id, b, name from w where b > 90000` (100k rows) | 173 to 183 | **88 to 89** | 40 | 149 |
| `select id, b from w order by b` | 277 to 282 | **78 to 79** | 400 | 152 |
| `... where b between 500 and 600` (1k rows) | 3 | **2** | | |
| `select count(*), sum(c) from w where b < 10000` | 159 to 161 | **52 to 54** | | |
| 20,000 `select * from w where id = N` | 601 to 603 | **582 to 594** | | |

- **The join:** `w_b` read alone (1M entries), each key `t.id` looked up
  in order. A b value is repeated about ten times, and is read once. It
  was 1M descents. What is left (profile): `bIdxInto` 18%, `bLookup`
  15%, `bEval` 9%, the store's search (`getMany`, `Node.lower`,
  `memcmp`) about 14%.
- **The range of 100k rows** switches to a scan in batches (the counting
  included). By its index's rows in key order it took 103 ms. Sorting a
  batch's 1,024 keys puts few on a leaf (`w` has 23,332 pages), so the
  store's search for them (`memcmp` 33%, `Node.lower` 13% in the
  aggregate's profile) is most of it: cache misses on the leaves' pages,
  we think (not measured).
- **The sort** became an index read alone, in order: no sort, and the
  wire reads the batch in order (9.105's 47% in `dataBatch` was reading
  the sorted permutation).
- **Point lookups:** an A/B of three rounds, alternating, gave 559 to 562
  against the base's 591 to 598. `bLevelPlan` now makes no plan for a
  primary key's point (every caller wanted a range). Before that change,
  the first build was 1.7% slower than the base.
- **`calib_index.lxl`** (in memory, a 200,000-row table, median of three
  runs, ns; batches on):

  | | before | now |
  |---|---|---|
  | a scan's row (the unit) | 28 | 28 |
  | an index range's entry, the index holding the column | 911 | 57 |
  | an index range's entry and its row (2%, rows scattered) | 1,093 | 483 |
  | the same, reads noted (the index's order) | 1,173 | 569 |
  | a lookup per outer row, keys in no order | 984 | 709 |
  | the same, keys in order | 431 | 218 |
  | the same, the outer table read through an index on the key | 964 | 266 |
  | a row read once and hashed | 565 | 560 |

**Checked against PostgreSQL 18:** 42 queries over a 3,000-row table
with NULLs and repeats in its indexed columns, and over two smaller
tables:
- the indexes: one and two columns, unique with NULLs, text, date, a
  varchar declared DESC, and a primary key of two columns;
- the queries: ranges, points, IN lists, ORDER BY ASC and DESC with and
  without LIMIT, MIN and MAX, aggregates, lookups INNER and LEFT, keys
  missing, and divisions by zero.

PostgreSQL and lexdb with batches on and off gave the same rows for 41.
The texts were under COLLATE "C" in PostgreSQL. The 42nd is a LIMIT with
no ORDER BY, where each picked other rows; lexdb gave the same rows on
and off.

**Tests:**
- **`store_getmany`** (new): `getMany` against `get` key by key. 108
  lists of keys, the same values and reads noted:
  - live, snapshot and block transactions;
  - with and without their own writes, in full and in part;
  - keys sorted, random, repeated and past the ends;
  - in a cache small enough that nodes are loaded meanwhile.

  Four planted bugs, all caught: the widening dropped, a node's range
  taken as closed, the own writes skipped, a node's lower bound lost.
- **`exec_batchindex`** (new): 400 random queries over a 2,600-row table
  with indexes of every kind above (and a collated one), run three ways:
  batches off, on, and on to `runRows`' sink. They must agree, errors
  included. 382 of them were also checked against the same table without
  indexes (not a LIMIT with no order, nor an error).
  - **What ran:** 73 read an index alone, 57 an index's rows, and 46
    looked keys up in an index's order. 155 gave their rows as an
    OutBatch.
  - **Ten fixed queries:** backward over more than a batch, the whole of
    an index, NULLs, and the collated text.
  - **In a transaction:** 150 more with its own writes.
  - **EXPLAIN ANALYZE's counts** are the row path's.
  - **Write skew:** another session's insert into the range read, or of
    a key looked up and missing, fails the commit with 40001, batches on
    and off, through an index read alone, an index's rows and an ordered
    lookup.

  Eleven planted bugs:
  - **Caught (nine):** NULL's marker misread, the collated text read
    back, rows put in key order, a repeated key's row mixed up, the own
    writes not merged, the lookups' reads not noted, the backward
    cursor, the primary key's parts read as marked, and the noted
    lookups' keys merged. The LIMIT guard taken off was caught by the
    counts only: its rows were the same.
  - **Not caught:** a change that does nothing (`ixCovers` for a level
    reading every column: `idxDecOf` refuses it anyway), and a part
    skipped wrongly (no query reaches a skipped part, so the skip was
    taken out: such parts are decoded and dropped).
- **Changed expectations:**
  - **EXPLAIN:** ", index only", and "batches N" for index paths (12
    tests).
  - **Rows in another order,** both queries with no ORDER BY:
    - `exec_ops`: `g like 'a_p%'` gives 6, 1, the index's order; it was
      switched to a scan before.
    - `exec_join`: `status = 'open' and due > 5` gives 2, 21: switched to
      a scan now (a range over 1/16 of the table).
  - **`exec_switch`:** its queries read a column their index lacks (v,
    y), since an index read alone never switches. One query shows that
    case. The cost mode's cases are at the new ratio: 1,000 and 1,300
    entries of 20,000 rows, 3 and 4 of 50.
  - **`exec_joincost`, `exec_joinorder`:** a full scan before lookups by
    its column is read through that column's index (five plans).
    `exec_joincost`'s 20-table chain now starts from `c1`'s index
    (optimizer 43). Every count is the same.
  - **`exec_batch`:** its index path now runs in batches (5 of 5).

The suite passes (113).

**Not done:**
- **A merge join.** The ordered lookups took the join to 101 ms against
  PostgreSQL's 80, so it was not tried. It would still remove the
  lookups' per-row work, about 30% of what is left.
- **The hash cap counting the columns used** (optimizer 41). A hash of
  `t` builds at 560 ns a row: 560 ms for `w JOIN t`, five times the
  ordered lookups. Counting only `t.id`, the cap would let the join
  order hash it, since its lookup cost (57) knows nothing of the order.
  It needs the columns used before the join order is chosen, and an
  ordered lookup's cost (about 8). Left for its own change, with the
  lookup's cost measured again: 709 ns now, 25 units, against the
  model's 57.
- **An index read alone in the join order's costs.** The columns used
  are known after the order is chosen (`narrow`), so only the rules
  after it (lookups in order, ORDER BY, the switch) use them.
- **IN lists over an index, and a primary key read backward,** in
  batches.
- **Keys read in place:** `Node.key` makes a string per entry. The
  store/index work is changing the index leaf, so no view of keys was
  added.
- **A range's rows read in key order across batches** (a true bitmap
  heap scan): it would change the rows' order.

### 9.108 Expressions of every type over batches; decoding in two steps; window rows from batches

Items 4 and 5 of lexdb-engines.md, and the window input left over from
9.105. Profiles at 78731801 (server CPU, the 1M-row `w` of 9.102):
- **`select id, a + b, price * 2, upper(city) from w`, 1,600 ms:** two
  outputs the batches did not compile sent every row to the row path:
  `eval` by name per row, and eval's checks of a function's name before
  it runs it (`isCatFn`, `isAgg`, `isWinFn`, `isTrig`, `isTsqlFn`, then
  `callMisc`, `callFn` and `callAt`'s chains): about 42% of the time.
- **`where a = 5` (71) and `where note like '%item 77%'` (137):**
  `bRunInto` and `fixedVal` about 60%: every column the level uses
  decoded for every row, `name` and `note` as a text value each.
- **Top-N, 90:** half decoding, the outputs of rows the heap drops.
- **The window query, 311:** `batchLevel`'s rows to `emit`, copied by
  `execSel`'s closure (`copyRow`, `rowBytes`), about 22%; `winValues`
  copying its key values twice.

**Compiled expressions** (`CX`, `cxOf`, `cEval`).
- **What:** an expression compiled once for a statement's run:
  - its columns by their places in the row (or in a row of the columns it
    reads, over a batch), not found by name per row;
  - its parameters as their values;
  - each function call bound once (`FnB`): the way `callAt` gives it,
    chosen from its name and number of arguments when compiled.
- **Exactly eval's values:** `eval`'s operations are now functions that
  both run (`unaryVal`, `binVal`, `castVal`; `call1`, `substrOf`,
  `concatOf`, `coalesceOf` taken out of `callAt`). A bound call runs one
  of them directly only where none of `callAt`'s earlier ways takes the
  name (sqrt, cbrt, exp, ln and log10 stay with `callFn`, which takes
  them first); when the direct one does not give a value, `callAt` runs
  by the name, so its error is the same. AND, OR and CASE evaluate as
  eval does (CASE's branch only when taken), `#try` gives NULL for an
  error, `||` keeps eval's array case (its function from `arrayConcat`,
  found when compiled), and the session's zone and the transaction's
  start are eval's (`CEnv`: a timestamptz's text, `now()`).
- **Not compiled** (eval runs them): subqueries, aggregates and window
  calls, sequence, session, lock and catalog functions (they need the
  session or a run), reg casts, T-SQL's typed division and AVG.
- **Over batches** (`BGen`, `BNode.Gen`):
  - **Outputs and ORDER BY keys** of any type (`outNode`): the integer
    and boolean nodes first, as before; else compiled. A compiled
    output's values are added to the batch as a column of values
    (`bAddVals`), so the OutBatch to the wire (9.101), the sort's
    `SortSet` and DISTINCT read it as any column.
  - **Conditions** of any type (`bLevelPlan`): a row is chosen where the
    value is true (eval's `truth`), as the row path checks it.
  - **Two shapes** run without a row and a walk per value, as `cEval`
    would run them: a bound function of one argument of a column
    (`upper(city)`), an operator of a column and a constant
    (`price * 2`).
  - **Errors:** an error on a row sends the batch, and the rest of its
    scan, to the row path, as for the integer nodes.
- **In the row path,** with batches on: a streamed SELECT's outputs
  (`outRow`, `OutC`: no Env per row when every output is a column or
  compiled), a sorted or DISTINCT SELECT's, a window's outputs (with the
  window values as `#agg`'s slots), and each level's conditions and the
  WHERE conjuncts after it (`Mats.cc`, `cp`, `allTrueC`: in their order,
  with eval for those not compiled, so an earlier false condition still
  hides a later one's error). With `SET lexdb_batch = off` the row path
  runs `eval` as before: the reference.

**Decoding in two steps** (`fillPick`, `bRunLazy`, `Lazy`).
- **How:** in a run of rows in one fixed layout, inside the leaf's scan:
  1. the simple LIKEs (literal text and %) on a text column no other
     condition reads run on the rows' bytes (`likeRaw`), nothing decoded;
  2. the other conditions' columns are decoded (`bRunCols`, the run
     loops of `bRunInto` over a list of rows), and the conditions run
     over the run;
  3. the level's other columns are decoded for the rows kept only.
- **Rows decoded whole, as before:** tagged rows (a date or a timestamp
  makes a row tagged: 9.76), long texts kept in the leaf, rows stored
  apart, and a range read merged with the transaction's writes. Their
  conditions run once the batch is full, and their rows join the others
  in order.
- **Exactly as before:** every condition is pure, and a row kept has all
  its columns. A condition's error, or a value a batch cannot hold, gives
  the batch to the row path from its start (`None`, as `bChoose`'s).
- **A LIKE on the bytes** (`likeRange`) is `likePieces` on a range: the
  same pieces, each between found by the runtime's search (`strFind`)
  from where the last ended; its first place in the row's bytes is in the
  text when any is. `likePieces` is now `likeRange` of the whole text,
  for the row path too.
- **Top-N's bar** (`Bar`, `sortBatches`): when the first key is an
  integer column of the first table, that column is read in step 2, and
  a row it puts after the heap's last kept row (as `skCmp` orders it:
  DESC, NULLS FIRST and LAST) is dropped before its outputs are decoded.
  A tie is kept (the heap's own comparison decides). The rows the
  conditions chose are counted, so EXPLAIN ANALYZE's counts stay the row
  path's.
- **Kept:** `bRunInto`'s whole-run path, for a level with no condition
  (scan3, scan9), for aggregates, joins' tables and lookups.

**Window rows from batches** (`winBatch`).
- A windowed SELECT over one table whose conditions all compile takes its
  rows from the batches: each kept row's columns put at their places, its
  bytes counted as `rowBytes` counts them, against `max_statement_mem`.
  No row goes to `emit` to be copied. A batch the batches cannot read
  goes to the row path from its start, as `batchLevel`'s.
- `winValues` builds its typed keys from the values borrowed
  (`skOfValsRef`: copied only into a key of values), and moves the order
  columns rather than copying them.

**Measured.** Server CPU in ms, medians, `vec/bench.py`, base 78731801
and these changes alternating, three rounds of three runs each, the median
of the rounds' medians. Other agents were running on the machine (load 1.3
to 2.7). The window query measured 188 in a quieter moment earlier; the
table gives the later, loaded rounds, where both builds were measured.
The last two rows stay on the row path (a scalar subquery in the WHERE):
compiled outputs and conditions there.

| query | before | now | PostgreSQL 1 core | SQLite |
|---|---:|---:|---:|---:|
| `select id, a + b, price * 2, upper(city) from w` (`expr_mix`) | 1,599 | **435** | 310 | 407 |
| `select id, b, name from w where a = 5` (`filt1pct`) | 72 | **48** | 40 | 36 |
| `... where a < 10` (`filt10pct`) | 78 | **60** | | |
| `select id, name from w where note like '%item 77%'` (`filt_like`) | 138 | **67** | 80 | 59 |
| `select id, b, name from w order by c desc limit 10` (`sort_lim`) | 90 | **46** | 90 | 42 |
| `row_number() over (partition by a order by c) ... where a < 20` (`window`) | 317 | **242** | 130 | 180 |
| `select * from w` (`scan9`) | 504 | 505 | 250 | 523 |
| `select id, b, name from w` (`scan3`) | 133 | 134 | | |
| `select id, a + b, c % 1000 from w` (`expr_int`) | 121 | 119 | | |
| `select city, count(*), avg(price) ... group by city` (`grp_text`) | 191 | 189 | 130 | 247 |
| row path: `select id, upper(city), price * 2 from w where a <> (select max(k) from d) and b > 10` | 1,895 | **1,244** | | |
| row path, top-N: `... upper(city) \|\| name ... order by c limit 5` | 1,741 | **1,100** | | |

Again after 9.107 (index reads in batches) was merged, against its
d9acc086, three rounds alternating (load 3 to 4): `filt1pct` 71 to 49,
`filt_like` 144 to 70, `expr_mix` 1,703 to 467, `sort_lim` 94 to 49,
`window` 335 to 249; the index paths `idx_range100k` 89 to 75 (its
range turned into a scan of the table by the switch, decoded in two
steps) and `join_lookup_agg` 106 to 105. Outputs the same by checksum.

What is left:
- **`expr_mix`:** decoding (`bRunInto`, `fixedVal`, `Decimal.fromBin`)
  about 15%, the wire about 15% (`dataBatch`, `Decimal.format`), the
  values themselves (`arith`, `mulExact`, `toUpperAscii`), and reference
  counts (`dup`) per value. A numeric is still a value per row.
- **Tagged rows** gain nothing from two steps: a table with a date or a
  timestamp column holds most rows tagged (9.76).
- **The window query:** the scan (with two steps), the full rows kept
  for the windows (a row of every column, most NULL, made and dropped
  per row), the sort and `winPartition`, and the output.
- **Index reads** (9.107): an index-only batch decodes its columns from
  the key, all at once, and an index's rows are fetched by their keys, so
  neither is decoded in two steps: `fillPick` reads such a level as
  `fillLevel` does, whole, and chooses its rows after (`bChoose`), as
  before. A level the switch (optimizer 19) turns into a whole scan of its
  table is decoded in two steps.
- **Not done:** the conditions of the tables joined (`bJoinPlan`'s) and
  of aggregates (`batchGroups`' own) still compile integer and boolean
  nodes only; a text compared with a constant could run on the bytes
  too, as LIKE does; a window's rows are still full rows, as its
  arguments and outputs read them by name where not compiled.

**Checked against PostgreSQL 18.** 40 queries over a 3,000-row table of
every type (`ex_e`), in Asia/Kolkata: expressions, filters (LIKE among
them), top-N, DISTINCT, windows, a join, errors. lexdb gave the same with
batches on and off for all 40. 28 gave PostgreSQL's output; the other
12 differ as lexdb did before, with or without batches:
- `upper`, `lower` and `initcap` change ASCII letters only (`été`
  gives `éTé`; PostgreSQL `ÉTÉ`): 5 queries;
- `round(NULL, 1)` is an error, "function round with 2 arguments does
  not exist" (PostgreSQL: NULL): 2;
- a numeric division's scale (16 digits; PostgreSQL 20): 1;
- `cast(t as varchar(3))` of a longer text is an error, 22001
  (PostgreSQL cuts it): 1;
- numeric field overflow's DETAIL in the message: 1;
- the order of rows with no ORDER BY: 2.

These are left as they were; they are not batch questions.

**Tests.**
- **`exec_batchexpr`,** new: random queries over a 2,600-row table of
  every kind of row (fixed, tagged, long texts kept in the leaf and
  apart, a dropped column and two added with defaults), joined at times
  to one of 300, run three ways as `exec_batchsort` does (batches off;
  on, the rows held; on, through the sink as OutBatches):
  - 600 committed, half in Asia/Kolkata and half in America/New_York;
    150 in a transaction with its own writes, and `now()` there;
  - expressions over numerics, texts, varchars, timestamptz, dates,
    booleans and NULLs: casts, `||`, upper, lower, substr, length,
    coalesce, abs, round, sqrt, exp, ln, concat, nullif, greatest, CASE,
    to_char, date_trunc, intervals; overflow, division by zero, a text
    not a number, a numeric too wide for its type;
  - selective LIKEs, simple and not, with `_`, ILIKE, NOT LIKE, `'%'`;
  - top-N with wide outputs, ORDER BY and DISTINCT of expressions, a
    join, windows, and a scalar subquery that keeps the row path;
  - 16 fixed queries (the benchmark's shapes among them), parameters,
    EXPLAIN ANALYZE's counts of a two-step filter, a top-N with its bar,
    a window and a row-path query, and a LIMIT reached before an error.

  All agree; 265 of the 600 gave OutBatches, 123 were errors.
- **Planted bugs:** 37 were planted; 35 were caught, 7 of them after the
  test gained what the first version missed (a LIKE matching `''`,
  `now()` in a transaction, sqrt, parameters, a window ordered DESC by an
  integer, a constant on an operator's left, a function's error after
  its direct way). The 2 not caught change nothing: a raw LIKE on a
  column another condition decodes anyway, and a window row's columns
  placed from 0 (a one-table query's first column is at 0).
- **One expectation changed:** `exec_batchindex`'s count of queries that
  read an index's rows in batches, 57 to 76 (and given as an OutBatch,
  155 to 164). The 19 new ones all have the condition `f.ci = 'k..'` on a
  column under a case-insensitive collation (a call the integer nodes did
  not compile, now compiled). Their results are the same three ways and
  as without indexes, as before.
- The suite passes (114).

### 9.109 Data changes without quadratic costs; front-coded leaves

Item 6 of [lexdb-engines.md](lexdb-engines.md) (DELETE with an index, 2 to
12 s for 10,000 rows) and recommendation 2 of
[lexdb-pages.md](lexdb-pages.md) (index leaves 4.5 times PostgreSQL's).

**What the DML was doing** (perf with the native symbol map; `perf` here
allows user-space call chains only, `--call-graph=fp --user-callchains`):
- **The DELETE with an index: 84% in `commitLive`'s check of its writes.**
  Before a commit applies, every write's leaf must be in memory
  (`writeNeeds`). `commitLive` went through the writes, stopped at the first
  missing leaf, loaded that one page and started again from the first
  write. 20,000 writes (rows and `w_b` entries) whose index leaves had left
  the cache made thousands of passes of thousands of descents each. How many
  depended on what the cache held, hence 2 to 12 s across runs; with every
  page cached the same DELETE took 350 ms.
- **INSERT ... SELECT: `Txn.ownRange`**, the transaction's own writes in a
  scan's range, went over every write the transaction had made, per call;
  the source scan calls it per batch (`scanLeaves`) while the INSERT's
  writes grow: quadratic in the rows. A CREATE UNIQUE INDEX checked each row
  with a scan of the new index, the same way.
- **DELETE decoded every column of every row it scanned** (UPDATE and DELETE
  read rows whole), then copied each row found twice.
- **Each write descended from the root twice** (`writeNeeds`, then
  `applyPut`/`applyDel`), and a leaf's arrays shifted an element at a time
  through `rt_swap`.

**What changed:**
- **A commit loads what it misses together.** Each pass over the writes
  gathers every missing slot (`commitLive`), `loadMany` reads them 32 at a
  time and installs them, and the cache is swept once after
  (`installOnly`, then `maybeEvict`): the pages just loaded and the nodes
  the pass's descents marked survive that sweep, so a commit never evicts
  its own leaves (sweeping per install did, and looped). A pass per tree
  level that misses, then one that finds nothing and applies.
- **`ownRange` searches.** Per tree written, the transaction keeps its keys
  sorted (`Txn.sortedKeys`): the keys added since the last call are sorted
  and merged in, then a binary search finds the range. `undoTo` drops them
  with the maps.
- **The last leaf again** (`Db.lastLeaf`): `descend` keeps the path to the
  last leaf it reached and the separators around it, and a key between
  them gets that path without a search. `Db.shape` counts changes to what
  a path may hold (a node set, loaded or dropped, a separator added or
  removed, a root set); the cache is used only while it is unchanged.
  Writes in key order (loads, ranges deleted) mostly skip the descent.
- **DELETE reads the columns it uses** (`delNarrow`, as `narrow` for
  SELECT): WHERE's and RETURNING's, the primary key's, and each index's
  columns, expressions and predicate. Rows of a table others reference,
  DELETE ... USING and a whole-row reference are read whole.
- **A leaf's keys and values shift by `replace`** (`insertStr`,
  `removeStr`): 3.2 times faster than `collections.insert`/`removeAt` in a
  microbenchmark, which matters with the leaves below (about 700 entries
  in an index's).
- **UPDATE is unchanged.** 74% of `update w set c = c + 1 where a = 40` is
  the scan decoding all nine columns of the million rows (`bRunInto`,
  `fixedVal`, `Decimal.fromBin`), 8% the commit. Decoding the filter's
  columns first (lexdb-engines.md item 4) is the batch decoder's work, not
  done here.

**Front-coded leaves.** A new leaf page type, `T_FLEAF` (6):
- Each key is front coded against the key before it on the page (the first
  against ""). The header has two forms, told by its first byte: below
  0x80, that byte is the shared length (0 to 127), then a varint of the
  tail's length and one of twice the value's length plus a suffix bit;
  from 0x80, a u32 holding shared (9 bits), tail (10), suffix (1) and the
  value's length (11). The encoder takes the smaller.
- **The suffix bit:** the value is the key's last bytes and is not stored.
  A secondary index's entry is its columns then the primary key, its value
  the primary key (`idxEntry`), so the primary key is stored once. The
  entry is unchanged above the page: `Node.val`, `get` and the scans give
  the primary key as before, a slice of the key. `fetch`, `indexOrScan`,
  `checkUnique`, `conflictOf` and `batch/indexonly`'s `fillIdxRows` read it
  so and need no change; an index-only read decodes the key, as before.
- **Every leaf is written so from now on**, tables' too (`leafPage`);
  `T_LEAF` pages (2) are read as before. An entry never takes more bytes in
  `T_FLEAF` than in `T_LEAF` (the u32 form is at most T_LEAF's 4 bytes, and
  holds any key and value a leaf can), so an old leaf always fits, and a
  directory changes page by page as its leaves are written. An older lexdb
  reports a T_FLEAF page as corrupt; the meta pages keep their magic, as a
  new one would make an older lexdb take the directory for empty.
- **Sizes.** `Node.size` is a leaf's bytes in T_FLEAF, counted exactly:
  `frontEntry` per entry, after the key before it. `applyPut` adds the new
  entry's and the next one's change, `applyDel` takes them off, `split`
  counts both halves (the right one's first key whole), a T_LEAF page read
  is counted when decoded. A key put between two only lengthens the next
  one's shared prefix, and a delete never grows the leaf, so the split's
  argument for MAX_ENTRY holds as before. Should a size ever be wrong,
  `leafPage` writes the leaf whole if it fits so.
- **In memory** a leaf read from a T_FLEAF page is made whole once
  (`frontLeaf`): the lazy body holds each key whole and a suffix value as a
  slice of its key, `ents` packing 20-bit starts and 12/11-bit lengths (a
  page's keys made whole can pass 64 KiB). Scans, `valView` and `lower` are
  unchanged; the cache counts the body's bytes (`nodeCost`).
- **The checkpoint** keeps the leaf's body as before and front codes it as
  the page is written (`bodyPage`). The log, the WAL's records, meta, list
  and internal pages, checksums and the replicas' follower are unchanged
  (the follower decodes pages with `decodeNode`).
- **CREATE INDEX sorts its entries** (`addIndex`), as PostgreSQL's and
  SQLite's builds do, so each goes past the tree's last and the leaves are
  left full; a unique index's duplicates are then neighbours.

**Measured** (wall ms, median of three, each run on other rows; `dml2.py`:
the data of 9.102, every page of `w` and `w_b` read first; PostgreSQL 18 on
a copy of `w` as `st_w`). Other agents' benchmarks ran on the machine, load
1 to 3; numbers within about 10% are noise:

| statement | before | after | PostgreSQL |
|---|---:|---:|---:|
| INSERT ... SELECT, 103k rows | 738 | **486** | 202 |
| INSERT ... SELECT with expressions, 103k rows | 1,220 | **570** | 185 |
| UPDATE of 10k rows | 257 | 264 | 66 |
| UPDATE of 103k rows | 571 | 576 | 596 |
| UPDATE of a 100k-key range | 320 | 305 | 242 |
| DELETE of 10k rows, `w_b` | 347 | **164** | 52 |
| DELETE from `w2`, no index (about 190k rows) | 564 | **349** | 99 |

The same statements with the cache cold (`dml.py`, a server started for
each of two rounds): the DELETE of 10k rows with an index 4,755 and 4,650
(2,097 to 12,799 across runs) before, **370 and 233** (153 to 851) after;
INSERT ... SELECT 855 and 815 before, 512 and 518 after.

**Index size** (`pg_relation_size`, a copy of `vec/ldata`):
- `w_b`: **42.3 MB to 6.4 MB** when built again by CREATE INDEX (sorted, its
  leaves full; 1M entries at 6.4 bytes); 8.8 MB when filled in the table's
  order (an index on an empty table, then INSERT of the million rows:
  leaves 70% full). PostgreSQL's is 9.3 MB. The estimate was 14 MB.
- `w` filled the same way: 95.6 MB to 88.1 MB (8-byte keys share most of
  their bytes).
- CREATE INDEX `w_b`: 13,955 ms to 3,109. INSERT of the million rows into
  an indexed empty table: 32,167 ms to 8,095 (`ownRange`).

**Index scans** (server CPU ms, median of 5, `bench.py`; before / this build
on the old data / this build, `w_b` built again):
`idx_range100k` 169 / 168 / 170, `idx_range1k` 2 / 2 / 2, `idx_range_agg`
156 / 157 / 159; a second round 168 / 181 and 180 / 173 (noise). The first
`idx_range_agg` after a start: 1,673 and 1,668 ms before, 1,700 and 1,707
after: almost all of it is the 100,000 rows fetched by key, not the index.

**Random inserts into an index**, the cost of bigger leaves (`w3` with an
index on `b`: 300k rows, 100k more, then 30% deleted): 1,476 / 839 / 746 ms
without front coding, 2,342 / 1,184 / 1,081 with it and leaves shifted by
`collections.insert`, **1,546 / 817 / 696** with `insertStr`.

**Tests:**
- `page_codec`: the leaf of three entries is 21 bytes, not 24; an index's
  300 entries 1,486 bytes, not 8,700, its values the keys' ends; keys
  sharing 280 bytes (the u32 header); a T_LEAF page read, its size counted
  front coded; each form through `nodeBody`, `bodyPage` and `repack`; 3,000
  random entries never larger than whole.
- `store_oldpages` (new): a data directory the store wrote at 78731801
  (`fixture.lxl`, its pages in base64; `gen.lxl.txt` made it), with a
  commit in its log only. Opened, replayed over its T_LEAF leaves, read
  forward, backward and by key, and by a follower; written and
  checkpointed: six leaves T_FLEAF, one still T_LEAF, the index's bytes
  8,700 to 1,621; opened again, and the follower again.
- `exec_dmlscale` (new): 30,000 rows with three indexes (a column, an
  expression, a filtered one) under a 512 KB cache, each step checked by
  counts through every index against counts by scan: DELETE, DELETE ...
  RETURNING, a block's INSERT ... SELECT read back through its own index
  and updated and deleted in it, serializable 40001 when another session
  commits into a range the block read and COMMIT when outside it, a
  cascade. Its output is the same at 78731801.
- **Changed expectations**, for smaller trees: `store_drop`'s page counts
  (785 to 747 pages, 15 to 14 internal); `store_snapshot`'s budget of old
  versions 3 to 1 (its 1,200 accounts now take 3 leaves, not 4, so 3 were
  never over it); `store_evict`'s keys start with their number (97 shared
  zeros put 680 keys in a leaf and the tree in two levels).
- The suite passes (113); the crash test, 20 rounds direct and 20
  buffered; the replica test.

**Not done, and next:**
- UPDATE's and the scans' decoding of every column (above).
- The commit still descends each write twice; sorting a commit's writes by
  key would let `lastLeaf` serve random ones too.
- A lazy leaf from a T_FLEAF page is made whole when read: about 3 times
  the page for an index's. Searching the page as it is needs restart points.
- Internal pages are not front coded.
- The native backend cannot compile a `match` on a `Result[[]byte, DbErr]`
  popped from an array ("opt: no outer field"); `loadMany` uses `isErr`.

### 9.110 A commit's bytes; the data file reserved ahead; large commits in key order

Three costs found by [lexdb-columns-study.md](lexdb-columns-study.md) 10:
a single-row commit writing 56 to 72 KB, a freshly loaded data file in
over a thousand extents, and 20,000 deletes by key in one transaction
taking seconds. Measured on the machine of 9.60 (btrfs over dm-crypt on
NVMe, the data directory without copy-on-write, 9.61), each timing under
a lock shared with the other agents' benchmarks; their compiles and test
suites still ran meanwhile, so spreads of 10 to 20% are noise, and runs
that looked off were repeated.

**A commit's bytes are the file system's.** A commit writes one log
frame, padded to a page (4.6): 4 KiB for a single-row commit. The rest of
`write_bytes` is btrfs's: an `fdatasync` after an `O_DIRECT` write into a
file without copy-on-write still has btrfs log the inode (as far as we
can tell, btrfs updates the inode item as each write completes), so every
flush commits btrfs's log tree: two or three 16 KiB nodes and the super
block. A 20-line probe
outside lexdb (a zeroed file in the same directory, a 4 KiB `O_DIRECT`
write and `fdatasync`, 2,000 times) writes exactly what a lexdb commit
does, in each of two sessions on different file system states:

| bytes written | session 1 | session 2 |
|---|---:|---:|
| the probe, per write and flush | 53,248 | 36,864 |
| lexdb, a single-row UPDATE, checkpoints off (`LEXDB_CKPT_KB` large) | 53,239 | 36,864 |
| of which lexdb's log | 4,096 | 4,096 |

Into a file reserved but not written (`fallocate`) the probe writes 69 KB
a flush: why `openSeg` writes its zeros (3). With checkpoints, a commit
also carries its share of their pages: 20,000 single-row updates, two
checkpoints and the shutdown's wrote 17,420 pages, about 3.5 KB a commit
(each random update dirties a leaf; 4 KiB a page). The measured 39 KB a
commit (38.8 to 39.1 over 10 s) is 4 KiB of log, about 3 KiB of pages and
about 32 KB of btrfs. At 32 clients a flush carries about 15 commits:
2.3 to 3.2 KB a commit, of which 256 bytes are log. The segments are
reused through `log.spare` (no zeros written while running), and the
meta page and the checkpoint's two flushes are a few pages a checkpoint.

So nothing in lexdb's format is out of proportion: a flush cannot write
less than a page, and the page is what a commit changed. What btrfs adds
per flush we found no way around without root: the only way to make the
drive's cache durable is the file system's flush path, and the writes
and flushes are already as few as the commits allow. On ext4 (not
measured: a loop device needs root here), an overwrite of written blocks
followed by `fdatasync` commits no journal when only the times changed,
so a commit there is its 4 KiB and the drive's flush. Nothing is changed
for it; Stats now count the log's bytes and the pages checkpoints write,
and the server's last line shows them.

Commit rates (`pgbench`, 10 s, TCP, a fresh copy of the 1M-row data each
run, median of three; `upd` an UPDATE of `w` by key, `ins` an INSERT into
`t` ON CONFLICT DO NOTHING by a random key):

| | before | after |
|---|---|---|
| upd, 1 client | 1,415/s, 0.71 ms, 38.9 KB | 1,472/s, 0.68 ms, 38.8 KB |
| upd, 32 clients | 20,852/s, 1.54 ms, 3.2 KB | 23,007/s, 1.39 ms, 2.7 KB |
| ins, 1 client | 1,421/s, 0.70 ms, 53.3 KB | 1,321/s, 0.76 ms, 36.9 KB |
| ins, 32 clients | 23,094/s, 1.39 ms, 3.0 KB | 19,626/s, 1.63 ms, 2.3 KB |

Unchanged within the noise (each row's three runs spread 15 to 45%; the
bytes move with btrfs's state, 37 or 53 KB a flush, not with the build).

**The data file in a few extents.** A checkpoint writes its new pages past
the file's end, in runs of up to 64 pages, 16 runs at once (9.63). Each
write past the end allocates its own extent, and with 16 in flight btrfs
put them wherever it had room as they came: a fresh load (`load.sh`: w
by COPY, `w_b`, d, t) left 452 extents of 64 pages. Now a checkpoint whose
pages pass the file's end first reserves the space (`fallocate`, through
the ring) from the end to the pages needed plus an eighth of the file, at
least 4 MiB and at most 256 MiB, in whole MiB (`reserveAhead`); the writes
then fill the reserved extents in place. The file grows in about log(size)
steps and at most an eighth of it is reserved and unused. The reserved
tail is past the meta page's page count, so it is never read; recovery
and older builds see the same pages as before. `fdatasync` makes the
size change durable with the pages, before the meta page is written. If
reserving fails (a file system without `fallocate`, no space), the store
stops trying and the file grows by its writes as before; the simulated
file system reserves nothing.

| fresh load (median of 3 loads; reads median of 5) | before | after |
|---|---:|---:|
| extents | 452 | **3** |
| sequential `O_DIRECT` read, 256 KiB blocks | 665 MB/s | **1,500 MB/s** |
| 1 MiB blocks | 1,300 MB/s | **1,700 MB/s** |
| load time | 7.77 s | 8.00 s |

The load is 3% slower; COPY of w 2.40 to 2.47 s and CREATE INDEX 3.06 to
3.17 s (both median of three), with or without the reservation (a build
with it alone loaded in 7.76 s), so it is the commit changes below, not
isolated further. The rest of the time is d's and t's loads and the
shutdown's checkpoint.

**Cold reads: a page decoded with one copy an entry.** With the file
contiguous, cold scans were bound by the loop thread's decoding: a
T_FLEAF leaf made whole (`frontLeaf`) copied each entry a byte at a time.
Now the tail and the value, which follow each other on the page and in the
body, are one `memcpy` (an `extern "c"` on byte slices, bounds checked as
any slice). A T_LEAF leaf (written before 9.109) was counted front coded
on every read (`leafSize`, as much as the read's decoding); now its size
is -1 when read and is counted when it is loosened to change, the only
time it is used. Cold queries (`cold.py`: a server started for each run,
the first query, median of 5; ms, and the server's CPU ms):

| query | before, its load | after, the old load (452 extents) | after, its load (3) |
|---|---:|---:|---:|
| `count(*)` of w | 303 (204) | 299 (146) | **211** (145) |
| `sum(a + b), max(c % 1000)` | 346 (245) | 339 (186) | **255** (187) |
| `city, count(*), avg(price)` | 471 (371) | 465 (311) | **380** (312) |
| `note like '%item 77%'` | 351 (250) | 343 (190) | **257** (190) |
| `count(*)` of t | 110 (78) | 110 (68) | **87** (65) |
| `count(*), sum(c)` where `b < 10000` | 344 (243) | 338 (184) | **252** (184) |

Either change alone gains little: on the scattered file the cheaper
decoding waits for the reads (299 against 303 ms), and the old decoding
kept up with the contiguous file's reads (count(*) of w 272 and 268 ms
with the old decoding, the same build on both layouts); together, 25 to
30%. Warm queries are unchanged.

**Large transactions.** 20,000 DELETEs of w by key in one transaction
(`w` with `w_b`; the ids of the study's `writes2.py`; `select count(*)
from w` first, as there). The study's 3.2 s did not reproduce here: the
same script took 1.0 to 1.5 s, 1.3 s typically, and 2.2 to 2.5 s with
the cache cold. The profile (perf, the native map; the data directory
`bd_ob`, which a build before 9.109 wrote):
- **The COMMIT was half the time** (840 of 1,340 ms): 8,900 leaves of `w_b`
  (old, whole leaves: 42 MB) not in memory, read 32 at a time, one page a
  read; and 33% of the CPU, of which `descend` 15% (each write descended
  twice, from the root, in the order made: random keys miss `lastLeaf`),
  `leafSize` of the old leaves read 11%, decoding 6%, shifting a leaf's
  entries (`removeStr`) 5%.
- The statements themselves: their parse 8%, finding the table (its
  catalog entry decoded per statement) 9%, the row read 9%: the same per
  statement as INSERT's, in the executor.

What changed:
- **A large commit in key order** (`commitOrder`, from 32 writes): each run
  of puts and deletes between creates and drops, tree by tree, and each
  tree's writes by key, stably (a key's writes keep their order; the last
  wins as before). A tree's writes already in order (loads, an index
  built) are left as they are after one pass; sorting them again had made
  a load a third slower. The writes are checked (`writeNeeds`) and
  applied in that order; the log keeps them as made, and replay gives the
  same rows (each key's last write; the trees' shapes may differ, as they
  may for any two orders).
- **`descend` from a finger**: `lastLeaf` keeps the separators around every
  node on the last path, and a descent starts at the deepest node on it
  whose range holds the key (as before only the leaf's), marking the
  nodes above it referenced as a full descent does. In key order that is
  mostly the parent.
- **A commit's missing pages read in order**: `loadMany` sorts the pages
  and reads each run of consecutive pages (at most 64) with one read, 32
  reads in flight. In key order a commit needs a tree's leaves in a row,
  which checkpoints write in key order.

Measured (wall ms, the COMMIT's own in parentheses; the server's CPU):

| 20,000 deletes in one transaction | before | key order, finger, decoding | and reads in runs |
|---|---:|---:|---:|
| `bd_ob`, quieter machine | 1,352 (838), 850 | 1,126 (615), 800 | **799 (294)**, 740 |
| a fresh load (T_FLEAF), quieter | 889 (362), 750 | 794 (283), 710 | **728 (223)**, 690 |
| `bd_ob`, final runs (median of 3) | 1,038 (533) | | **819 (304)** |
| fresh, final runs | 866 (326) | | **802 (243)** |
| fresh, cache cold (`select 1` first) | 2,220 | | 2,244 |
| 20,000 INSERTs, final | 617 | | 553 |
| 20,000 UPDATEs of `a`, final | 679 | | 668 |

The cold case is the reads: each DELETE needs its row's leaf (14,700
leaves read one per statement, at the drive's 100 us a random 4 KiB
read here through dm-crypt: 108 us by a probe at queue depth 1). What is
left warm is the statements' own work in the executor (parse, the
catalog per statement), the same for INSERT, and in the commit loosening
the leaves it changes and shifting their entries.

**Tests:**
- `store_order` (new): 30 commits of 32 to 432 random puts and deletes over
  two trees interleaved, a key written three times in one (put, delete,
  put: the last wins), and a commit with a create, writes to it, a drop
  and writes after the drop; a 64 KB cache, so the commits load leaves
  and evict; against a model by scan and by key, after a simulated crash
  (replayed from the log in the order made) and after a checkpoint and a
  reopen. It fails with the order made unstable.
- `store_reserve` (new, a real directory): 20,000 rows in 40 commits, a
  checkpoint after each; after each the file holds its pages, in whole
  MiB, at least 4 MiB, at most an eighth (or 4 MiB) and 1 MiB past them;
  it grows in at most 12 steps; reopened with a commit to replay; the
  audit passes.
- **Changed expectation:** `page_codec`'s old-format leaf reads with size
  -1, and 598 (counted front coded, as before) once loosened.
- `store_oldpages` passes unchanged: no page, log or meta format changed.
- The suite passes (118); the crash test, 20 rounds each, by default (the
  ring), with `LXL_URING=1` and with `LXL_URING=0`; the replica test.

**Not done, and next:**
- The 3% slower load is not explained.
- The executor's per-statement work (a table's catalog entry decoded for
  each statement, its parse) is now most of a large transaction's time.
- `loadMany` may hold 32 reads of 64 pages (8 MiB) at once, where it held
  32 pages.
- A commit's sorted writes to one leaf could be applied together (one
  shift of its entries, not one each).

### 9.111 UPDATE's search: a batch used again, tagged rows in two steps; automatic statistics

The brief: `update w set a = a + 1 where id % 1000 < 10` (10,000 of the 1M
rows) took 257 ms against PostgreSQL's 66, 74% of it the scan decoding
every column of every row (`bRunInto`); UPDATE should choose its rows by the
WHERE's columns and read whole rows only for the rows it changes. And
automatic statistics (lexdb-optimizer.md section 44, built in the same
branch).

**What the UPDATE was doing at 61d57286.** The 257 ms and its profile were
taken before 9.108 was merged. Since 9.108 an UPDATE's search over the
first table's batches (`batchLevel`, `fillPick`) already decodes in two
steps: the conditions' columns for every row, the others for the rows
kept. At 61d57286 the statement took 119 ms, and the profile (perf, call
chains) showed:
- `newBatch` 27% inclusive, `dup` 17% under it, drops 5%: each fill made a
  batch of every column the level reads, BROWS (1,024) slots each, the
  four value columns' slots each a `Val.Null` made (dup) and dropped. A
  fill that keeps 10 rows of 1,024 paid for all of them.
- the condition (`bNarrow`, `bEval`, `checkedRem`) 10%; the decoding of the
  conditions' column (`bRunCols`) 5%;
- the writes: `updRow` 6%, `copyRow` 6%, `rowPrefix` 3%, the commit 6%.
- A table with a date or a timestamp (tagged rows, 9.76) was not decoded in
  two steps at all: its rows went to `bRowInto` whole (9.108: "tagged rows
  gain nothing from two steps"). The same UPDATE on `us_wt`, `w` with a
  timestamp column added: 326 ms; `select id ...` with its WHERE 80 ms.

**What changed:**
- **A lazy fill's batch is used again** (`bReuse`, `fillPickIn`). The
  caller gives back the batch it is done with (`spare`); the next fill
  keeps its value columns as they are and makes new integer and NULL
  columns (cheap: `array` of ints and bools, no per-slot dup). Every slot
  a fill decodes is written, a NULL too (`bNull`: NULL flag and value), so
  no value of the last use is read: readers read only the rows in `idx`,
  all decoded. A batch is used again only when it is of the plan (as many
  columns, BROWS value slots where needed); `batchLevel` (UPDATE, DELETE,
  the row path's SELECTs) and `eachOut` (a streamed SELECT: its
  OutBatch's columns taken back after `eachB`, the outputs' added columns
  dropped; not a joined batch) give theirs back. fillLevel's whole fills
  and the other callers make new ones, as before.
- **Tagged rows in two steps** (`bTagLazy`, `Lazy.bf`, `Lazy.br`,
  `placesOnly`). A run of tagged rows in a leaf is decoded at the places
  of the conditions (and of the LIKEs run on the bytes for fixed rows,
  which a tagged row cannot), the conditions and the top-N's bar run over
  the run, and the other places are decoded for the rows kept, while the
  leaf is in hand. `bRowInto` reads a tagged row up to the plan's last
  place, so a plan of the first places stops early. Rows with long texts
  in the leaf, rows stored apart and reads merged with the transaction's
  writes are decoded whole, as before. A kind its column's batch cannot
  hold, or a condition's error, gives the batch to the row path from its
  start, as for fixed rows.
- **UPDATE without FROM writes the rows it found** (`updRow` given the
  found row and the new one), not copies of their first columns
  (`rowPrefix`, twice a row).

**Why not narrow the search as DELETE does (`delNarrow`, 9.109)?** An
UPDATE writes every row back whole, so a search reading only the WHERE's
columns would have to read each found row again by its key: a descent and a
whole decode a row, where the two steps decode the kept rows' other columns
in place for almost nothing. The two steps already are "the WHERE's columns,
then whole rows for the rows changed", in batches. What they still do not
cover, and the UPDATE reads whole there as before: the row path (batches
off, or a WHERE none of whose conditions compile, such as `k <> (select
...)` alone), an index's rows (9.107: fetched by key, decoded whole), rows
with long texts or stored apart, and a range merged with the
transaction's own writes.

**Behaviour kept.** Nothing after the search changed: RETURNING
(`retAddOld`), foreign keys (`childSide`, `parentSide`, the cascade),
indexes' old and new entries (`changeIndexes`), UPDATE ... FROM
(`onceEach`), the row locks (`lockFound`: FOR UPDATE when a key changes,
else FOR NO KEY UPDATE, 9.86), and the reads noted (`scanLeaves` notes a
leaf's range as before; the two steps change only what is decoded of it).
lexdb has no triggers.

**Measured** (wall ms, `\timing` of each statement, median of 5 runs, the
median of three rounds, each round base, this branch with the automatic
statistics off, then on; one data directory, a copy of `bd_ob` with `us_wt`
added; every timing under the agents' shared lock, load 1.3 to 5 from
other agents' builds and tests). PostgreSQL 18 on fresh copies (`us_w`,
`us_wt`, vacuumed and analyzed), its first round of three (it slows as its
tables bloat: `upd10k` 75, 118, 146 in its three rounds):

| statement | before | after | after, statistics on | PostgreSQL |
|---|---:|---:|---:|---:|
| `update w set a = a + 1 where id % 1000 < 10` (10k rows) | 119 | **79** | 80 | 75 |
| `... set c = c + 1 where a = 40` (10k) | 127 | **91** | 89 | 107 |
| `... where id % 1000 < 100` (100k) | 403 | **332** | 618 | 366 to 621 |
| `update w set c = c + 1` (1M) | 3,319 | **2,887** | 2,909 | 3,999 |
| `... where id between 200000 and 299999` (100k by key) | 335 | **284** | 292 | 462 |
| `... where id between 500000 and 500999` (1k by key) | 3.9, 4.6 | **3.2, 3.4** | 3.2, 3.3 | 6.9 |
| `... where id = 123457` (one row by key) | 1.0, 1.2 | **0.8, 0.8** | 0.7, 0.8 | 1.3 |
| `... where b = 4242` (one row by index) | 1.0, 1.2 | **0.8, 0.8** | 0.8, 0.8 | 1.6 |
| tagged (`us_wt`), `where id % 1000 < 10` | 326 | **114** | 117 | 58 |
| tagged, `where id % 1000 < 100` | 621 | **379** | 587 | 250 |

- The last three rows of the first part are medians of 21 runs in two
  rounds each (the 5-run figures were noisy: checkpoints).
- **"statistics on":** the 100k-row UPDATEs at 618 and 587 ran beside an
  automatic analysis of the table (1.3 s, taking turns) that the earlier
  statements had made due (lexdb-optimizer.md 44); in the rounds without
  one they took 323 and 465.
- **What is left of `upd10k`** (perf, this branch): the scan 57% (the
  condition `id % 1000 < 10` over a million rows 15%, decoding `id` 10%,
  the leaves' walk), the new integer and NULL columns per fill (`bReuse`)
  6%, the writes 20% (`updRow`, `encRowOf`, `copyRow`), the commit 7%. PostgreSQL's 75 is its whole statement.
- **Tagged rows** still cost more than fixed ones (the conditions' column
  is found by walking the tags): `select id from us_wt where id % 1000 <
  10 and c = -5` 79 ms, `w`'s 41.

**SELECTs** gain the same (server CPU ms, `vec/bench.py`, two rounds of
base then this branch, under the lock): `filt1pct` 47, 45 to **38, 39**;
`filt10pct` 56, 55 to **47, 48**; `filt_like` 67, 66 to **49, 49**;
`idx_range100k` (switched to a scan) 73, 77 to **66, 63**. The other 26
queries of `queries.txt` are within noise (`scan3` 133, 132 / 137, 134;
`sort_all` 78, 80 / 83, 78). Earlier, not under the lock: `select * from
w where id % 1000 < 10 and c = -5` 94 to 55; on `us_wt`, 255 to 86.

**Checked against PostgreSQL 18** (`pgcmp/`): 12 UPDATEs on a 20,000-row
copy of `w` with NULLs in three columns, an expression index, a timestamptz
in Asia/Kolkata and a foreign key ON UPDATE CASCADE from another table:
filters, RETURNING, UPDATE ... FROM, the key changed, timestamptz
arithmetic in the zone, a division by zero and an integer out of range part
way. The same rows (RETURNING's sorted), the same two errors, the same
table after (sums of every column) and the same child rows.

**Tests.**
- **`exec_updrand`** (new): the same 420 random UPDATEs run twice, each on
  a store of its own from one seed, with batches off (the reference) and
  on; every result (tag, RETURNING rows sorted, error), the tables after
  every 25, and the indexes' agreement with the table compared:
  - `u`: 1,500 rows (a batch and part of another, so batches are used
    again), fixed and tagged rows, long texts in the leaf and apart, NULLs
    in every column but the key; indexes on `k`, `lower(t)`, `j` where `b`,
    unique on `v`; a foreign key to `p` and one from `c`, both ON UPDATE
    CASCADE; the session in Asia/Kolkata;
  - shapes: filters of every type (LIKE on the bytes among them),
    RETURNING, UPDATE ... FROM (a row joined twice), the key changed (`c`
    follows), a key range, one row by key, by an index, the row path (a
    scalar subquery), errors part way (division by zero in a SET and in
    the WHERE, smallint and numeric out of range, a text not a number, a
    unique and a foreign key broken);
  - 20 blocks with their own earlier writes (INSERT, then UPDATEs over
    them and the table), committed or rolled back, one aborted by an error;
  - two sessions: an UPDATE's row locks (FOR NO KEY UPDATE lets FOR KEY
    SHARE in and keeps FOR UPDATE out; FOR UPDATE when it changes the key;
    SKIP LOCKED skips its rows), write skew (the second COMMIT 40001), a
    block whose UPDATE scanned the table fails (40001) when another commits
    a row into its predicate first, and one that read a key range commits.

  All 420 the same; 325 updated rows (57,933 in all), 33 errors.
- **Planted bugs:** a reused batch's NULL columns kept (171 of 420 the same),
  a tagged row's other places not decoded for the rows kept (119), the raw
  LIKEs' places missing from a tagged row's first step (377): all caught.
  Not caught: a NULL slot's value not cleared in a reused batch (`bNull`'s
  second line): every reader checks the NULL flag first, so the clearing is
  for safety, not needed today.
- `exec_batchexpr` (SELECTs over tagged rows, three ways) and the rest of
  the suite pass unchanged (118 with the two new tests).

**Not done, and next:**
- The row path's UPDATE (batches off, a WHERE that does not compile) and
  an index's rows still decode whole.
- The integer and NULL columns are still made per fill (6% of `upd10k`): reusing them needs every writer of a batch to write a slot's
  NULL flag both ways.
- The condition itself (`id % 1000 < 10`: `checkedRem` per row) and
  `bNarrow`'s vectors per node.

### 9.112 Column leaves

The user decided to build column leaves for table trees as
[lexdb-columns-study.md](lexdb-columns-study.md) section 7 measured them
(after [lexdb-pages.md](lexdb-pages.md)): a table's leaf stored a column at
a time on today's 4 KiB pages, lightly encoded and bit-packed, held as rows
while it changes and encoded when a checkpoint writes it (WiredTiger's
split between the in-memory and the on-disk page).

**The format.** A new leaf page type, `T_CLEAF` (7), in `lexdb_page`; the
columns' codec is `lexdb_cols`.
- Page: `[16..18)` n, the rows; `[18..20)` K, the keys' bytes; `[20..22)`
  L, the columns' bytes; `[22..22 + K)` the keys, each front coded against
  the key before (a varint of the bytes shared, a varint of the tail's
  length, the tail); then L bytes of columns. The rest of the page is zero.
- The columns: a version byte (1), the rows' layout number (u16, the
  number in the rows' own bytes, 9.50), np the places (u8), np kind bytes
  (lexdb_exec's `PK_*`), then a block per place in order. A block is a
  codec byte, with `0x80` when a NULL bitmap follows (a bit per row, 1
  NULL, (n + 7) / 8 bytes; left out when no row of the leaf is NULL there),
  then the codec's data:

| Codec | For | Data |
|---|---|---|
| 0 none | a dropped place | nothing (the bitmap keeps its rows' NULL bits as written) |
| 1 FOR | integers | zigzag varint of the least value (base), u8 width w (0..56), uvarint greatest less base, then each value less base in w bits, bit-packed least significant bit first; a NULL row 0 |
| 2 raw | integers too wide for 56 bits | zigzag varints of the least and greatest, then each value at its kind's width, little-endian |
| 3 bool | booleans | a bit per row (a NULL row 0) |
| 4 text | texts | a u16 end per row (of the column's bytes), then the bytes |
| 5 dict | texts of few values | u8 entries less 1, a u16 end per entry, the entries' bytes, u8 code width, each row's entry in that many bits |
| 6 units | numerics of one display scale | u8 scale, then as FOR the value times 10^scale |
| 7 bin | other numerics | as text, each value's `Decimal.toBin` bytes |

- **The encoder** (`encodeRows`) takes a leaf only when every row is in
  the fixed form (byte 8) of one layout the tree's spec has, and parses in
  it to the byte: its length its parts', a NULL place's fixed bytes zero and
  a NULL text's end its predecessor's, booleans 0 or 1, ends in order, the
  bitmap's spare bits clear. Then every value is kept exactly: integers at
  their bits, texts and other numerics as their bytes, a numeric as units
  only when the bytes rebuilt from the units are its bytes (checked per
  value). So the rows rebuilt from the columns are the rows given, byte for
  byte: `lexdb_cols.rowOf` (one row, without decoding the leaf) and
  `allRows` (a column at a time, the rows appended). `LEXDB_COLCHECK=1`
  decodes every leaf encoded and compares (the tests and crash runs use it).
- A text is a dictionary when that is smaller than ends and bytes: its
  distinct values in order of first use, given up at 256, or once 24 or
  more are three quarters of the rows seen (the study's rule).
- **Self-describing:** the page holds its layout's kinds, so a follower,
  recovery and every reader decode it without the table. A reader that
  reads columns as values (the batches) first checks the leaf's kinds
  against its table's layout of that number (`cLayoutOk`); a mismatch reads
  the rows rebuilt.

**In memory.** A leaf read from a `T_CLEAF` page, or written as one by a
checkpoint, is a column leaf (`Node.isCols`): its body holds its keys whole
(as a lazy leaf's, with empty values) and then its columns (`cols`), with
the columns' directory parsed once (`cdir`: per place its codec, NULL
bitmap, data, base, width, greatest, scale, entries). In a checkpoint's
`PageOut` its body starts `\xff\xff` (no row body can: a key is at most
`MAX_KEY` bytes), and `bodyPage` makes the page from it.
- `Node.val(i)` rebuilds row i (`rowOf`): a point read, `get`, `getMany`,
  the row path's scans, a snapshot's, a follower's, all see the row's bytes.
- `valView` is not for a column leaf (it panics); the batch decoders check
  `isCols` first.
- `loosen` (before a change) rebuilds every row (`allRows`) as one string,
  the keys and values slices of it, and counts the leaf's size in T_FLEAF.
- `nodeCost` counts the body and the directory.

**The store and the executor.** The store learns each table tree's
layouts from the executor (`Store.setColSpec`, called by `findTable` with
`Table.layouts`); trees without (indexes, the catalog, companion trees)
keep row leaves. A table's tree that the transaction itself created (CREATE
TABLE AS, CREATE and INSERT in a block) is given its layouts at once, its
layouts uncommitted: a rollback drops the tree. Until 2026-11-30 it was not
(only committed layouts were given), so such a table's rows were checkpointed
as row leaves and stayed rows, a leaf being encoded again only when it
changes; `VACUUM` converts a table made so before (test `exec_ctas_cols`). What a column leaf holds does not depend on the spec being
right: given wrong kinds the encoder either refuses the rows or keeps them
byte for byte. `LEXDB_COLUMNS=0` (or `Store.setColumns(false)`) writes row
leaves only; column leaves already on disk are still read.

**The fallback.** A leaf is written as rows (T_FLEAF, as before) when:
- a row is not in the fixed form: tagged (a long text, `encLong`; over 255
  places; a date or time value), or a value stored apart (a stub);
- its rows are of two layouts (after ALTER TABLE, until its rows are
  written again); one layout per leaf, no layout chosen per row;
- its columns and keys do not fit the page.

**Rows per leaf (refill).** A column leaf of w holds 67 rows, against 43
rows a page as rows, so a table's changed leaf holds more rows than a page
of rows:
- **At commit** a leaf of a tree with a spec splits when its rows pass what
  a column leaf of them is estimated to hold (`leafRoom`): `PAGE - 22` over
  the tree's ratio of column bytes to row bytes, less 3%, at most four pages
  of rows (`CAP_LEAF`). The ratio is sampled by encoding the leaf about to
  split, at first and every 64th split (when it is about as full as a column
  leaf: a smaller leaf counts its dictionaries and headers more), and
  updated by the checkpoint's encodings of leaves over a page of rows.
- **At checkpoint**, before the roots are taken, `refit` goes down every
  changed node of each tree with a spec: a changed leaf over a page of rows
  becomes a column leaf if it fits one; else it is cut (`cutLeaf`) into
  column leaves that do (as many rows as estimated, then 10% fewer until
  they fit), or into pages of rows when its rows do not encode. A cut is a
  split (`hang`, factored out of `fixOverflow`, puts the new leaf in its
  parent, and parents that overflow split in turn); snapshots keep the
  leaf's version from before (`willChange`).
- No merges, as before (an empty leaf leaves its parent).
- **A bulk load into an empty table** (`applyBulkLoad`) sizes its leaves the
  same way. From 513bc194 (2026-11-27) to 2026-11-30, a load of 100,000 rows
  or more in one transaction (`DIRECT_COL_MIN`) packed them to a page of rows
  instead, and nothing merges leaves, so each became a column leaf under half
  full. One COPY of TPC-H SF1 `lineitem` gave 207,341 leaves, 28.9 rows each,
  43% full, 856 MB; packed by `leafRoom` it gives 83,673 leaves, 71.7 rows each,
  96% full, 346 MB, with the same COPY time (5.5 s) and a quicker checkpoint
  (2.8 s against 3.6 s). Test: `exec_colsfill_bulk`. A database loaded in those
  days keeps its half-full leaves until reloaded.

**Leaf skipping.** A column leaf keeps each integer place's least and
greatest (FOR's base and range; raw's two varints). A level's conditions,
and the batch aggregates' WHERE, that compare an integer column with a
constant (either side), and ANDs of them, become ranges per place in the
batch plan (`BPlan.ranges`, `cRanges`); `fillBatch` and `fillPick` skip a
column leaf whose range of such a place misses one, or whose rows there are
all NULL (`cExcluded`). Parents keep no summaries. Numerics' units are not
used for skipping yet.

**Reads.** The batch scan's run decoders hand a column leaf to its own:
`bRunInto` to `cRunInto` and `bRunLazy` to `cRunLazy`, which decode a
column at a time from the columns, only the places used, in the two steps
of 9.108 (the conditions' places for every row, the rest for the rows
kept). An integer run is unpacked in one pass, a dictionary's entries are
made once per leaf and its codes looked up, a text is a slice of the leaf,
a simple LIKE runs on each text in place (a dictionary's entries matched
once). A transaction's own writes in a scan's range go through the row
path, as before (`scanLeaves` gives way).

**Compatibility.** T_LEAF (before 9.109) and T_FLEAF pages are read as
before and written again, as column leaves or as T_FLEAF, when they change;
a data directory changes leaf by leaf. An older lexdb reports a T_CLEAF
page as corrupt (its check of the type). The log, meta, list and internal
pages are unchanged.

**Measured** (wall ms, the median of 3 runs of each query in `bench.py`,
two passes, each on a data directory this build loaded fresh by COPY with
column leaves on and off, `w_b` built, ANALYZE run; the same binary,
`LEXDB_COLUMNS=0` for off; other agents' benchmarks held off by a lock; two
off passes agreed within 4% on the geometric mean and 1% on `qL.txt`):

| Query | Off | Column leaves | Ratio |
|---|---:|---:|---:|
| `count` | 25.0 | 12.5 | 0.50 |
| `filt1pct` | 54.0 | 31.0 | 0.57 |
| `idx_range_agg` (a scan with statistics) | 55.5 | 36.0 | 0.65 |
| `sort_lim` | 49.0 | 32.5 | 0.66 |
| `sub_in`, `sub_exists` | 42.5, 42.5 | 28.5, 28.0 | 0.66, 0.67 |
| `filt_agg` | 34.5 | 23.0 | 0.67 |
| `filt10pct` | 73.5 | 51.5 | 0.70 |
| `expr_agg` | 69.5 | 50.0 | 0.72 |
| `join_hash_agg`, `join_hash_rows` | 58.0, 64.5 | 42.0, 47.5 | 0.72, 0.74 |
| `grp_int` | 56.5 | 41.0 | 0.73 |
| `idx_range100k` (a scan) | 87.5 | 66.0 | 0.75 |
| `minmax_text`, `distinct`, `sub_corr_sel`, `pk_range100k` | | | 0.86 to 0.87 |
| `expr_int`, `grp_text`, `scan2`, `scan3` | | | 0.87 to 0.90 |
| `window`, `distinct2`, `scan9` (`select *`), `expr_mix`, `filt_like`, `sort_all` | | | 0.91 to 0.96 |
| `pk_point20k` | 616.5 | 632.0 | 1.03 |
| `join_lookup_agg` (lookups into t's column leaves) | 106.0 | 113.0 | 1.07 |
| `idx_range1k` | 5 | 6 | (noise) |

- **Lists:** `queries.txt` geometric mean 0.807 (passes 0.789 and 0.827),
  total 4,696 to 4,219 ms; `qL.txt` 0.827, 2,708 to 2,454 ms. The study
  expected 0.86 and 0.865.
- **Size:** `w` 88.1 MB to 61.4 MB (30% smaller; the study's 40% was from
  93.7 MB, before 9.109's front coding, and stored the key as a column):
  14,934 leaves of 67 rows, 96% full; 55.2 bytes a row of columns (the
  study's 55.7) and 3.1 of front-coded keys. The data file 117.8 to 84.6 MB.
- **Cold `count(*)`** (a server started for each of 5 runs, the file
  evicted, O_DIRECT): 351 ms to 210 (40% faster); `count(*), sum(c) where b
  < 10000` 393 to 238.
- **Writes**, server CPU µs per statement (20,000 statements in one
  transaction, a fresh copy each of 3 runs; "with checkpoint" counts the
  server's whole life less an idle one, so its shutdown checkpoint is in):

| Statement | Off | Columns | Off, with checkpoint | Columns, with checkpoint | Shutdown checkpoint, ms |
|---|---:|---:|---:|---:|---:|
| SELECT by key | 27.3 | 29.1 | 27.4 | 29.1 | |
| UPDATE one column, random keys | 31.3 | 41.8 | 40.7 | 58.5 | 209 to 355 |
| DELETE, random keys | 37.7 | 47.8 | 56.2 | 72.1 | 384 to 505 |
| INSERT, ascending keys | 27.2 | 27.0 | 29.4 | 29.4 | 61 to 64 |

  - A random update costs 10.5 µs more while it runs (its leaf rebuilt as
    rows) and 17.8 µs more counting the checkpoint (the leaf encoded), on a
    statement of 41 µs: the study expected about 14. Per changed leaf the
    checkpoint takes about 32 µs (11,000 leaves in 355 ms, writes
    included) against 16 µs for a row leaf. Inserts in key order are
    unchanged.
  - Autocommit (10,000 statements, a log flush each, 3 runs): an update 229
    to 260 µs of CPU and 7,591 to 8,412 ms wall in one run, 239 to 251 µs
    and 7,756 to 7,805 ms in a second with the order reversed: noisy, about
    5% more CPU. A delete 261 to 287 µs; an ascending insert 217 to 219.
  - Before the tuning (rows rebuilt a place at a time, bytes copied one at
    a time) the update was 49.1 µs and 70.1 with its checkpoint.
- **PostgreSQL 18:** `w` loaded as `cl_w` into both, the same updates,
  deletes and inserts on both (lexdb's with column leaves), 14 queries
  (aggregates, groups, LIKE, ranges, NULLs, rows by key): all the same, one
  only under `COLLATE "C"` (`max(note)`: PostgreSQL's database collation
  orders spaces differently, unrelated).

**Tests:**
- `cols_codec` (new): 880 random leaves of every place kind (integers at
  their limits, booleans, numerics of one scale and of many, texts of few
  values and of many, a dropped place), every NULL pattern, at the bitmap's
  edges (1, 7, 8, 9, 63, 64, 65 rows and more): rebuilt whole and row by
  row byte for byte, each value read in place and in runs from several
  starts, ranges right; every codec used; the refusals (two layouts, a
  tagged row, a stub, a NULL place with bytes, a boolean of 2, a long row, a
  spare bit, an unknown layout); units against `toBin`.
- `exec_cols` (new): a store with column leaves against one without, the
  same statements, every result compared batches on and off: column leaves
  and the fallback both; ADD and DROP COLUMN and a widening retype with
  column leaves on disk; a transaction's own writes over them, rolled back
  and committed; write skew (40001 on both); reopened.
- `exec_cols_diff` (new): 10 rounds of random tables (each column of a
  random type and NULL share), random changes (ranges, single rows,
  deletes, an added column, a transaction), checkpoints between, 4,000
  random queries (filters with the constant on either side, LIKE, IS NULL,
  groups, orders, limits, point reads, aggregates) against column leaves
  off: all the same, leaves skipped by their ranges.
- `exec_colsfill` (new): loads in key and random order (A's table under 80%
  of B's pages), leaves of two layouts and long texts cut into pages of
  rows, a root leaf cut and then a crash (A reopened from its last
  checkpoint and log), a snapshot across the cuts, 40001.
- `exec_oldformats` (new, 9.109's approach): data directories written by
  SQL at 78731801 (T_LEAF) and 61d57286 (T_FLEAF), checkpointed with a
  commit in the log only: opened, four queries give what those builds
  give, a follower reads every tree as the store; written (column leaves
  appear beside the old leaves), the same as a copy without column leaves,
  reopened, the follower again.
- **Planted bugs**, each caught: a value off by one in the batch decoder;
  booleans inverted in the rebuilt rows; a dictionary's LIKE inverted; an
  integer read wrong at one row; refit after the roots are taken (caught
  only after the crash was added to `exec_colsfill`); a range's bound off
  by one; a constant on the left not turned round.
- **Changed expectations,** both from leaf skipping: `exec_switch`'s scan
  after a switch reads 1,386 rows, not 20,000 (x follows the key);
  `exec_hashagg`'s per-row subquery reads 326,750 rows of o, not 499,500.
- The suite passes (121), with `LEXDB_COLCHECK=1` and without; the crash
  test, 20 rounds direct and 20 with `LXL_URING=1`; the replica test.

**Not done, and next:**
- (Done in 9.114.) A leaf of two layouts was written as rows, so after an
  ALTER TABLE a table's leaves stayed rows until their rows were written
  again. Its rows are now rewritten in the current layout when the leaf is
  encoded, and clean leaves of rows are converted by scans and VACUUM.
- A changed column leaf rebuilds all its rows (about 8 µs for 67), and the
  checkpoint encodes it whole (about 16 µs): the write cost above.
- The encode runs inside the checkpoint's hold of the store (as the row
  leaves' bodies did), so a large checkpoint holds commits for longer.
- Skipping uses integer places only, in the leaf (parents keep no
  summaries); numerics' units and text dictionaries are not used for it.
- Keys are front coded (3.1 bytes a row of w); the study stored an integer
  key as a column (about 1).
- No FSST, no byte-aligned variants, no larger pages (as decided).

### 9.113 Dates, times, floats, uuids and byteas in the fixed layout; leaves skipped by time ranges

9.112's column leaves take only rows in the fixed layout (9.50). Reviewing
it showed that any row with a value of date, time, timestamp, timestamptz,
double precision, real, uuid or bytea was in the tagged form, and so was
its whole leaf, since 9.76 said "the fixed layout does not take them yet".
A table with a `created_at`, as most have, therefore got no column leaves
at all. Long texts (over `LONG`) still make a row tagged, leaf by leaf.

**The kinds** (`PK_*`, the same bytes in `lexdb_cols`' `K_*`):

| Kind | Byte | In the fixed part | Its value |
|---|---|---|---|
| `PK_DATE` | 7 | 4-byte word | days (`Val.Date`; outside int32: the tagged form) |
| `PK_TIME` | 8 | 8-byte word | microseconds (`Val.Time`) |
| `PK_TS` | 9 | 8-byte word | microseconds (`Val.Ts`) |
| `PK_TSTZ` | 10 | 8-byte word | microseconds since the epoch, UTC (`Val.Tstz`) |
| `PK_F8` | 11 | 8-byte word | the double's bits (`math.bitsOf`) |
| `PK_F4` | 12 | 4-byte word | the real's bits |
| `PK_UUID` | 13 | variable (its end) | its 16 bytes |
| `PK_BYTEA` | 14 | variable (its end) | its bytes |

- **The helpers:**
  - `wordOf` (a value to its word, None if not of the place's kind) and
    `wordVal`;
  - `varBytes` and `varVal`;
  - `isWordKind` and `isVarKind`, with `readIntK` reading by width.

  `encFixed`, `fixedVal` and `layOfKinds` use them, so every reader of a
  fixed row (the batches, the row path, `decFixed`) sees the new kinds.
- **In column leaves** the words are integers to the codec (`C_FOR`
  bit-packed, or `C_RAW`), with their least and greatest. Uuids and byteas
  take the codec's text form (`C_TEXT`), never a dictionary. `cCols` gives
  each word back as its value (`wordVal`) and each uuid or bytea by
  `varVal`.
- **Tables made before 9.113:**
  - **Before their catalog row is written again.** Their stored current
    layout has text places where `placeKinds` now gives the new kinds.
    `encFixed` keeps writing in it (`olderKinds`: places equal, or the
    stored one text and the current one of 9.113's kinds). So a row with
    a NULL date is fixed and one with a date tagged, exactly as before.
  - **After their next CREATE or ALTER** (its catalog row written,
    `encTable` adding the current layout), new rows take the new kinds.
  - **Rows already written** keep their form; all forms are read.
  - Tested with a switch that makes `placeKinds` give the old kinds
    (`setLegacyKinds`).

**Leaves skipped by time ranges.** 9.112 skipped column leaves only by
integer columns' least and greatest. A condition comparing a date, time,
timestamp or timestamptz column with a value of its own type
(`BNode.ValCmp`, whose constant `bValCmpOf` has already made the column's
type in the session's zone) now gives a range too (`cRangesOf`,
`cRangeAdd`). Values of one such type compare as their words do.
- **A range records the kind it is of:** 0 for any integer kind, else the
  date or time kind. A leaf's place must be of that kind for the range to
  apply, so a column retyped (a date made a timestamp) does not compare
  its older leaves' days with microseconds.
- **Floats are not ranged:** their bits are not in their order.
- `BPlan.ranges` is now (place, kind, least, greatest) per range.

**Measured.** An events table, 1M rows: id bigint, `at` timestamptz
following the key (31 s apart), kind, user_id, amount numeric, ok
boolean, note text. Loaded and analysed by each build; server CPU ms,
median of 3, under the shared lock:

| | 9.112 (tagged rows) | 9.113 |
|---|---:|---:|
| data file | 65 MB | **24 MB** |
| leaves | 16,336 rows | 5,882 columns |
| `count(*)` | 35 | **26** |
| one day, `count`, `sum(amount)` | 174 | **8** |
| one week, by kind | 112 | **11** |
| six hours of rows (697) | 91 | **3** |
| `where user_id = 4242` | 59 | **13** |
| by kind, whole table | 190 | **117** |
| the load (wall) | 5.3 s | 6.2 s |

**Checked:**
- **Values:** a table of every new type with NULLs, 20,000 rows. Its
  output was the same:
  - with column leaves on and off;
  - as 9.112's build (tagged rows) gives;
  - as PostgreSQL 18 gives, 47 lines in America/New_York.
- **Edges:** a date of 4713 BC and one of 294276, timestamps at ±infinity,
  -0, NaN and ±Infinity doubles, a real at its greatest. All read back as
  written through a checkpoint (`exec_rowkinds`).
- **The fuzz tables, unchanged** (dates, timestamptz, doubles, long
  varchars): now in column leaves. 2,200 queries were the same with
  column leaves on and off, plus 700 with batches on and off.

**Tests:** new `exec_rowkinds`:
- a new table's rows all fixed;
- values as written, after a checkpoint (column leaves), with batches off;
- five date and time ranges skipping leaves, with the row path's rows;
- a pre-9.113 table writing as before, then after ALTER in its new layout;
- the edges.

The suite passes (126), also with `LEXDB_COLCHECK=1`. Crash runs, 6 rounds
in each I/O mode, pass.

### 9.114 Leaves of rows made column leaves: rows converted to the current layout; scans and VACUUM

A checkpoint wrote a changed leaf as a column leaf (9.112) only when every
row in it was in the fixed form of one layout. Three kinds of leaf
therefore stayed rows for good:
- **After ALTER TABLE.** A column added or dropped makes a new layout, and
  a leaf holding rows of two was written as rows until every row in it was
  written again. Migrations (Django's, Alembic's) add columns all the time.
- **Tables made before 9.113.** Their stored current layout has text places
  for dates, floats and the like, so a row with a date is tagged, and its
  leaf rows, until the table's next DDL.
- **Clean leaves of rows.** T_LEAF and T_FLEAF pages from before column
  leaves: a checkpoint writes changed leaves only.

**Rows converted when a leaf is encoded** (`lexdb_cols.convertRows`). When
a leaf's rows are not all in one layout, `encodeRows` (through
`encodeConv`) rewrites each into the fixed form of the spec's current
layout, and encodes those; when one does not convert, the leaf stays rows.
Rows already in one layout take the encoder as before, untouched.
- **The current layout** is the spec's last: `encFixed` writes rows in
  `Table.layouts`' last (the number `nl - 1`), and refuses to write while
  that is not the table's kinds (between a schema change and its catalog
  row, `syncLayouts`).
- **Read as the executor reads them:**
  - a fixed row through its own layout (a dropped place, or a NULL bit,
    NULL);
  - a tagged row (`encRow`; not long: byte 6) value by value;
  - a place past the row's (written before the place was added): the
    column's missing value (`placesMissing`). The executor gives these as a
    row of the current layout (`Spec.fill`, made by `encFixed`); "" when all
    are NULL; when `encFixed` cannot write them (`fillOk` false), a row
    lacking a place does not convert.
- **Written as `encFixed` writes them:** NULL as NULL; a dropped place
  left NULL; an integer at its place's width when it fits; any other value
  only to a place of its own kind, its word or bytes copied (a tagged
  numeric's text made `Decimal.toBin`, as `varBytes` makes it, and a tagged
  real's 4 bytes and date's 8 as words); texts, byteas and numerics only
  under `LONG` bytes. So a row converted is the row `encFixed` writes for the
  values read, byte for byte.
- **Not converted** (the leaf stays rows): a long row (tag 6), an
  interval, a text where a date is now (and every other change of kind but
  an integer's width), an integer too wide for its place, a date outside
  int32, a row of more places than the layout, a value stored apart.
- A row already in the current layout is taken as it is: the encoder then
  parses it to the byte, as before.
- `LEXDB_COLCHECK=1` compares the rows the region gives back with the
  converted rows, byte for byte, and each converted row with its row as
  given, value by value (`placeTexts`: words as integers, texts and bytes as
  bytes, numerics as `Decimal` shows them, a tagged numeric from its text).

**Only committed layouts.** A row converted names its layout by number, so
the layout must be one every reader will know. `findTable` reads the
catalog through its transaction, which sees its own uncommitted ALTER: it no
longer gives the store a table's layouts from a catalog row its own
transaction wrote (`Txn.wrote`). An ALTER in a block that rolls back is so
never a layout rows were converted to. `setColSpec` also keeps the layouts it
has when given fewer that begin them (a snapshot's older catalog: layouts are
only added to). So the store learns an ALTER's layout from the first
statement after it that finds the table; until then a leaf's rows are
converted to the layout before, which is as good for every reader.

**Snapshots.** A converted leaf's rows change their bytes (not their
values), and a snapshot older than the layout they now name could not read
them. So a leaf whose rows were converted is kept for the snapshots that may
read it, as a commit's change is (`willChange`), in the checkpoint
(`leafBody`, `refitLeaf`) and in a clean leaf's conversion.

**Pre-9.113 tables get the layout of their kinds.** `bootstrap`, at open on a
primary (not a replica), now calls `upgradeLayouts`: each table whose stored
current layout differs from `placeKinds` only by text places where 9.113's
kinds are (`olderKinds`) gets its catalog row written again, as DDL writes it
(`encTable` adds the current layout), in one transaction with the catalog's
version bumped. Its new rows then take the new kinds, and its leaves of older
(tagged) rows are converted as they are encoded. `olderKinds` stays in
`encFixed`, for a table not given its layout yet (a store opened without
`bootstrap`, and the tests' `setLegacyKinds`).

**Clean leaves of rows rewritten.** A clean leaf of a table tree (one with
layouts) that is rows is converted the way a commit changes one
(`lexdb_store.upgradeLeaf`, in one hold of the store): its version kept for
snapshots (`willChange`), its rows encoded (`colBody`, converted if need be)
and the node made the column leaf in memory (`repack`, as `refitLeaf` does),
its version moved on, and its path marked changed (`markDirty`, copy on
write: the next checkpoint writes the path to new pages and frees the old).
Its rows not encoding, it is marked (`SlotMeta.upg` 2) and not tried again
until it changes or its tree's layouts do. Leaves are 1:1: a leaf of 43 rows
from a T_LEAF page becomes a column leaf of 43 rows (no refill).
- **By scans.** The batch scan (`scanLeaves`) notes each clean row leaf of
  a table tree it reads (`noteLeaf`): its first key, queued (at most 4,096).
  Each checkpoint, before it takes the trees, converts the first
  `UPG_BUDGET` (256) queued (`upgradeQueued`), loading those evicted
  meanwhile, each in a hold of its own (not in the checkpoint's).
- **By VACUUM.** `VACUUM [table, ...]` (any form; `VACUUM ANALYZE` then
  analyzes, as before) walks the named tables, or every table, leaf by leaf
  (`upgradeTree`, with read-ahead), converting each, and takes a checkpoint
  after every 2,048 converted (`VACUUM_STEP`) and at the end, so the changed
  leaves never fill the cache. Not in a block (as before), and nothing on a
  replica.

**Measured** (the store's CPU, medians of 3, a copy of the data directory
each run, under the shared lock; base: this build's parent):
- **Commits and checkpoints of normal work, unchanged.** A 1M-row table
  like w, in column leaves:

| | base | 9.114 |
|---|---:|---:|
| 20,000 updates of random rows, one transaction: statements | 1,127 ms | 1,126 ms |
| the same, the server's whole life (its shutdown checkpoint in) | 1,433 ms | 1,431 ms |
| its shutdown checkpoint, wall | 310 ms | 311 ms |
| 20,000 inserts, ascending: statements | 446 ms | 445 ms |
| `count(*)`, column leaves (a scan noting leaves) | 95 ms | 96 ms |
| `count(*)`, leaves of rows (4,096 noted) | 136 ms | 137 ms |

- **ALTER TABLE w ADD COLUMN e int, then `update w set e = id where id % 50
  = 0`** (20,000 rows, every leaf):

| | base | 9.114 |
|---|---:|---:|
| leaves after the checkpoint | 20,002 rows, 5,145 columns | **12,640 columns**, 2 rows |
| the server's whole life | 904 ms | 1,165 ms |
| its shutdown checkpoint, wall | 409 ms | 750 ms |
| `count(*)` | 26 ms | **12** |
| `count(*), sum(c) where b < 10000` | 42 | **24** |
| `group by a` | 58 | **40** |
| `group by city` | 190 | **163** |
| `select id, b, name` (1M rows) | 216 | **188** |
| `count(e), sum(e)` | 44 | **23** |

  The checkpoint encodes 12,640 leaves as columns where base wrote 20,002
  of rows (and 5,145 of columns): about 21 µs a leaf more.
- **VACUUM of 1M rows** (w; wall, the cache cold, 3 runs within 1%):
  T_FLEAF leaves (20,104, written with column leaves off) 621 ms, 540 ms of
  CPU; T_LEAF leaves (about 23,300, `ldata`) 650 ms, 554 ms of CPU: about 27 µs a
  leaf, reads and checkpoints included. Warm, 455 and 510 ms. Every table of
  `ldata` (w, t, d), warm: 717 ms.
- **The budget.** 512 queued leaves converted at a shutdown (its two
  checkpoints) cost 12 ms of CPU and 12 ms of wall more: about 24 µs a leaf.
  So 256 a checkpoint add about 6 ms and 1 MB of writes (and at most 256
  page reads, outside the store's hold) to a checkpoint the log brings every
  32 MB: the checkpoint of 20,000 random updates (about 10,000 leaves)
  takes 310 ms, so about 2%. A table
  of 20,000 leaves is converted by scans alone over about 80 checkpoints;
  VACUUM does it in well under a second.
- **`ldata`** (9.109's 1M-row w and t and the small d, all T_LEAF), a copy
  opened by this build:

| | Pages the trees reach | Data file |
|---|---|---:|
| as written | 41,072 T_LEAF, 256 internal | 169.3 MB |
| 33 queries (scans), then a shutdown | 40,560 T_LEAF, 512 T_CLEAF | 190.8 MB |
| VACUUM, then a shutdown | 10,226 T_LEAF (the indexes', the catalog's), 30,846 T_CLEAF | 190.8 MB |

  The 33 queries (bench's list, and every table read whole) gave the same
  output as the base build's on the untouched data, after each step and
  reopened. The file does not shrink: leaves are converted 1:1, their old
  pages freed for reuse (the file grew by the pages written before the old
  were freed, and its reservation). w's queries after VACUUM: `count(*)` 24
  to 17 ms, `count(*), sum(c) where b < 10000` 54 to 44, `group by a` 55
  to 45, `group by city` 197 to 179, `select id, b, name` 219 to 198 (a fresh
  load's column leaves, fuller, give 12, 24, 40, 163, 188).

**Checked:**
- **Fuzz** (`cmpup.sh`, after `cmpcol.sh`): `gen.py`'s table (every kind,
  long varchars), as is, without dates, and with texts under 256 bytes;
  loaded, checkpointed, its 1,200 queries; then ADD COLUMN (a default), an
  update, DROP COLUMN, updates, deletes, inserts; the queries with batches
  on and off; VACUUM; the queries again; every output the same with column
  leaves on and off, 13 seeds (8 with `LEXDB_COLCHECK=1`). Its table's
  leaves after the ALTER: every one columns when no row is long, about half
  when one row in 40 has a text of 256 bytes or more.
- **Crash test:** worker 0 now adds a column (with a default) in even
  rounds, drops it in the next odd round divisible by 3, and VACUUMs `log`
  every 1,500 operations; 8 rounds with `LEXDB_COLCHECK=1`, and 6 rounds in
  each I/O mode, pass. The replica test passes.
- **Planted bugs**, each caught by `exec_upgrade`: the missing value ignored
  (a lacking place NULL); no `willChange` for a clean leaf converted (the
  old table's snapshot); none in the checkpoint's conversion (the mixed
  leaves' snapshot, through `refitLeaf`); the layouts of the transaction's
  own catalog row given to the store (the rolled back ALTER: rows in a
  layout that is gone, 5 of 6 queries failing).

**Tests:** new `exec_upgrade` (store A with column leaves, B without; every
query with batches on and off):
- ADD COLUMN with a default and DROP COLUMN on a table of column leaves,
  a row of every leaf updated: every leaf columns, all 3,000 rows in the
  third layout; a block's snapshot from before reads as before; one taken
  after the leaves' last change, before the layout they are converted to,
  too; an ALTER in a block, rolled back: no row in its layout;
- a pre-9.113 table (`setLegacyKinds`): tagged rows, no column leaves;
  `upgradeLayouts` gives it a layout, a new row takes it, VACUUM converts
  every leaf (a snapshot from before reads as before);
- a leaf with a long text and a table with an interval stay rows; a second
  VACUUM and scans do not try them again;
- VACUUM of a table written as rows; `VACUUM ANALYZE` still runs;
- a scan queues leaves, and checkpoints convert 10 at a time (a budget of
  10);
- A crashed and reopened from its last checkpoint and log: the same.

Changed: `cols_codec` (rows of two layouts, and a tagged row, now convert;
the strict parse's refusals are of rows in the current layout);
`exec_colsfill` (its root leaf, of two layouts, now also holds long texts, so
it is still cut). The suite passes (127), also with `LEXDB_COLCHECK=1`.

**Found:** a tagged row whose first value is a time starts with its tag,
8, which is `FIXED`, so it is read as a fixed row and fails ("a row's
layout number"). Fixed in 9.115.

**Not done, and next:**
- Leaves converted while clean keep their rows (a T_LEAF page's 43 of w's
  against a column leaf's 67), so a table converted by VACUUM is about 40%
  bigger and slower to scan than one loaded fresh. VACUUM could join
  neighbouring leaves as it converts them.
- A scan only notes leaves; they are converted at the next checkpoint, which
  a read-only server takes only at shutdown.
- A reader holding a table's catalog from before an ALTER (not a snapshot:
  an UPDATE's scan, say) that meets a row converted to the new layout fails
  with "a row's layout number", as it already did for rows other sessions
  wrote in it. (Fixed in 9.120: a conflict, and run again.)
- Old column leaves of a table's earlier layout are left as they are.

### 9.115 Tagged rows whose first value is a time

**The bug.** A tagged row (9.31) begins with its first value's tag. A
time's tag is 8, and so is `FIXED`, the first byte of a row in the fixed
layout (9.50). So since 9.50 a tagged row whose first place held a
non-NULL time was read as a fixed row: "a row's layout number" or "a row's
variable part", or in principle wrong values. Every query of such a table
failed. Such rows were written by:
- tables made before 9.113 whose first column is a time (a time made the
  row tagged);
- since 9.113, a table whose first column is a time and whose row is
  tagged for another reason (an interval, say);
- `LEXDB_ROWFMT=tagged`.

9.114's review found it. Data written so by 95d0678c and by 0b9a5fea
reproduced it: every query of both tables failed.

**New rows.** `encRow` writes a row whose first value is a time in the
long form (9.31: tag 6, its column count, its values), which every reader
reads, even with no long text in it. No row beginning with 8 is written
tagged again. Such rows are taken by the row path, not the batch decoders,
and stay rows in column leaves' trees (the converter takes no long
rows). They are rare: a time first, and a value the fixed layout does not
take.

**Rows already written** are told from fixed rows (`lexdb_cols.timeTagged`):
- **Which tables:** only a table one of whose layouts has a time as its
  first place (`timeFirst`) can hold them. A pre-9.113 table gets such a
  layout at its first start by a 9.114 build (`upgradeLayouts`, before
  any session or checkpoint). Rows of other tables starting with 8 are
  fixed, as before, at the cost of one test per row.
- **The test:** in such a table a row beginning with 8 is tagged when it
  reads to its last byte as a tagged row (`taggedFits`) and does not read
  as a fixed row (`fixedFits`, the encoder's checks).
  - `taggedFits` requires each value's tag to be one its place's kind in
    the current layout holds (a text place, as older layouts gave dates and
    the like, any but an integer, boolean or numeric). It also requires
    the first value to be a time of day (0 to 24:00 in microseconds), and
    at most the layout's places.
  - `fixedFits` requires a known layout, its length its parts', NULL places
    empty, booleans 0 or 1, the ends in order, and the bitmap's spare bits 0.
- **Read both ways,** a row stays fixed, as every row read before. For
  that, a tagged row's time and next values would have to make a valid
  layout number, bitmap, NULL places and ends summing to its length.
  - **Layout number:** a time of 00:00, or any multiple of 1024 seconds,
    gives 0.
  - **Bitmap and ends:** checked against the layout's kinds.

  No such row has been found. The likeliest cases read as tagged, as
  written:
  - 00:00 and 00:17:04 with `interval '20 months'`;
  - a table of only (time, interval), written by 95d0678c;
  - the test's tables.
- **Where it applies:**
  - every place that tells the forms apart: `decRowNeed`, `bRowInto`, the
    two fixed-run decoders (a run stops at such a row);
  - in `lexdb_cols`, `encodeOne` (such a row is not encoded as fixed), the
    converter (it reads such a row as tagged and converts it: 9.114) and
    `placeTexts`;
  - the tests' counters.

**Tests:** new `exec_timetagged`.
- **Setup:** rows written as older builds wrote them (`setLegacyTimeRows`;
  `setLegacyKinds` for a pre-9.113 table), then the store opened again.
- **Checks:** every value read back, through the batches and the row path;
  the rows that read both ways; then a checkpoint and VACUUM (the
  pre-9.113 table's leaves become column leaves), new rows in the long
  form, and a reopen.
- **Planted bug:** with the test made to answer "fixed" always, every
  query fails as before.

**Live:** tables written by 95d0678c (time, interval) and by 0b9a5fea
(pre-9.113: time, date, numeric, text), 5,000 rows each. The old build
fails every query. This one reads every value as written:
- after updates and an insert;
- with batches off;
- after VACUUM with `LEXDB_COLCHECK=1`;
- after a restart.

**Other checks:**
- the suite (128), also with `LEXDB_COLCHECK=1`;
- crash runs, 6 rounds in each I/O mode, and the replica test;
- fuzz, columns on and off, batches on and off, and 9.114's ALTER and
  VACUUM fuzz: the same;
- ordinary tables' queries (the column-leaf list): times unchanged.

### 9.116 A sequence counting down to a positive least value stopped the server

`nextval` takes a block of values at a time (9.88). How many fit before
the sequence's bound was computed under a guard against overflow:
- `max - n`, counting up;
- `n - min`, counting down.

The guards' own sums overflowed instead: `min + 2^63-1` with a positive
`min` (`increment by -5 minvalue 80`), and `max - (2^63-1)` with a
negative `max`. Lexell stops the process on an integer overflow, so the
server stopped (`integer overflow at lexdb_exec.lxl`) at the first
`nextval`. The guards now test the signs first: the distance can only
overflow when `n` and the bound are of opposite signs. `exec_seq` has
both cases.

Found by a probe of sequences against PostgreSQL 18; its other findings
are in lexdb-gaps.md 2.2.

**Not fixed:** any integer overflow in the executor stops the whole
server, and every session with it, not the statement.

### 9.117 ALTER TABLE: primary keys changed, identity columns, NOT VALID, notices

The user asked for ALTER TABLE and ALTER COLUMN to work much better, adding
a primary key to a table above all. The target is what migration tools
(Django, Alembic, Rails, Prisma) and people write, answered as PostgreSQL
18 answers. A probe of those statements against both servers found:
- every change of a key refused ("a table's primary key cannot be
  changed");
- no identity forms of ALTER COLUMN, and serial or identity columns refused
  on a table with rows (0A000);
- no NOT VALID, VALIDATE CONSTRAINT or RENAME CONSTRAINT;
- no notices at all (IF EXISTS's "skipping");
- the sequence leftovers of lexdb-gaps.md 2.2.

**A new key is a new tree.** A table's rows are kept in a tree under their
key (a table made without one under a hidden one, 9.88), so changing the
key rewrites the table. The forms:
- `ADD [CONSTRAINT name] PRIMARY KEY (cols)`, and `PRIMARY KEY` on a column
  ADD COLUMN adds;
- `ADD [CONSTRAINT name] PRIMARY KEY USING INDEX ix`;
- `DROP CONSTRAINT` of the key, and DROP COLUMN of one of its columns,
  which drops the key as PostgreSQL's does;
- several in one statement, as Prisma writes them: `DROP CONSTRAINT
  t_pkey, ADD CONSTRAINT t_pkey PRIMARY KEY (a, b)`.

ALTER TABLE's actions change `Table.pk` as they come. The table is
rewritten once, after them (`rewrite`, which ALTER COLUMN TYPE's `retype`
became, 9.36):
- **The rows** are read from the old tree, through a copy of the table as
  the actions left it. Each gets its new values (a type's, a column
  filled), is checked, and goes to a new tree under its new key.
- **In key order.** The keys are sorted, unless they already come in order
  (an id filled as the rows came). Two of one key are 23505.
- **The indexes** are all made again when the key changes: their entries
  hold it. Their entries are sorted and written as CREATE INDEX writes them
  (`fillIndex`, which `addIndex` now shares). The old trees are dropped.
- **What is held** is each row's key and bytes and the entries, not the
  rows decoded, and counted against max_statement_mem: the bench's 1M rows
  fit its default 256 MB. A USING still makes its rows by a query and
  holds them, as before.
- **The same key in the end** (dropped and added again on the same
  columns) rewrites nothing.

**The hidden key.**
- Adding a key to a table without one drops the hidden column and its
  sequence. Its place stays, as a dropped column's does (9.35).
- Dropping the key adds a new hidden column. Its rows are numbered 1, 2,
  ... in the old key's order, and its sequence is set to go on after
  them.

**PostgreSQL's checks and errors:**
- a second key, 42P16 "multiple primary keys for table ... are not
  allowed";
- a column missing (42703) or named twice (42701);
- a name taken: by a constraint (42710), or by a relation, the key's own
  index's among them (42P07);
- a NULL, 23502 "column ... contains null values": the key's columns are
  made NOT NULL, and stay so when it is dropped, as in PostgreSQL 18;
- two equal keys, 23505 "could not create unique index ...", DETAIL "Key
  (a)=(2) is duplicated.";
- a key a foreign key needs (no other unique index of its columns), 2BP01
  with PostgreSQL's DETAIL and HINT. With CASCADE those foreign keys go,
  with its notice ("drop cascades to constraint ... on table ...").

**USING INDEX.** PostgreSQL's checks, in its order:
- 42704, no such index;
- 55000, an index that is a constraint's, or another table's;
- 42809 with its DETAIL: not unique, an expression, filtered, or a column
  not in the default order.

`ADD [CONSTRAINT name] UNIQUE USING INDEX ix` makes the index the
constraint's. A name given renames the index, with PostgreSQL's notice.

**The key's name** is `Table.pkName`, kept in the catalog row ("" is the
table's name and `_pkey`). It comes from `ADD CONSTRAINT name PRIMARY KEY`,
and from CREATE TABLE's `CONSTRAINT name PRIMARY KEY`, whose name was
ignored before. It changes with RENAME CONSTRAINT.
- A table renamed now keeps its key's name, as PostgreSQL's index keeps
  its name. Before, the key took the new table's name.
- Rails' rename_table renames the key itself (`ALTER INDEX old_pkey RENAME
  TO new_pkey`), and its sequence through `ALTER TABLE seq RENAME TO`.
  Both now work. REINDEX and CLUSTER find the key's index by its name.

**What goes with a new key:**
- *Foreign keys* name their columns, and each statement finds the key or
  unique index holding them (`keyIndex`), so neither the table's own nor
  those referencing it change.
- *Views* keep their text and read the table as before.
- *Statistics:* the old tree's row is deleted, and the new tree's rows are
  counted for the automatic statistics (optimizer 44), which then analyze
  it.
- *Column leaves:* the store is given the new tree's layouts at once
  (`setSpec`), not from the first statement after the commit (9.114). A
  new tree's rows are all in the layout its catalog row will have, and a
  rollback drops the tree, so 9.114's reason does not apply. Without it, a
  checkpoint before the next statement read the table wrote its leaves as
  rows (17 leaves of rows for 3,000 rows in the test), and they stayed
  rows until VACUUM. ALTER COLUMN TYPE's rewrite did the same before this.

**Identity columns.** ALTER COLUMN c and then:
- `ADD GENERATED {ALWAYS | BY DEFAULT} AS IDENTITY [(options)]`. Its
  errors, in PostgreSQL's order:
  - 22023 not an integer;
  - 55000 not NOT NULL;
  - 55000 already identity;
  - 55000 a default.

  It makes the sequence `t_c_seq`; the rows there keep their values.
- `SET GENERATED ...`, `SET` each sequence option, `RESTART [WITH n]`, in
  any number in one action, as ALTER SEQUENCE's. RESTART outside the
  bounds is now PostgreSQL's 22023 "RESTART value ... cannot be greater
  than MAXVALUE ...", for ALTER SEQUENCE too (it was setval's 22003). A
  column not identity (a serial one) is 55000.
- `DROP IDENTITY [IF EXISTS]`: the sequence goes, NOT NULL stays.
- An identity column's type change retypes its sequence, as PostgreSQL's
  does (Django's AutoField to BigAutoField). A serial column's sequence
  keeps its type.

**Columns added over rows with a value per row.** These were 0A000:
- serial;
- identity;
- a default calling nextval;
- now also `gen_random_uuid()`, `random()` and `clock_timestamp()`, made
  per row.

They are filled by the rewrite, in the rows' order. For a table without a
key that is the order they came in, as PostgreSQL's heap order. For a keyed
table it is key order, where PostgreSQL's is physical. Those three
functions were not counted as volatile before: a default of one was made
once per statement, so every row of a multi-row INSERT got the same uuid.

**NOT VALID and VALIDATE.**
- `ADD CONSTRAINT ... CHECK (...) NOT VALID` and `FOREIGN KEY ... NOT
  VALID` skip the rows there. New rows are checked.
- `VALIDATE CONSTRAINT name` checks them: 23514 or 23503. Another kind is
  42809 with its DETAIL, and no such constraint is 42704.
- Such constraints' names are in `Table.invalid`, in the catalog row after
  the key's name.
- `pg_constraint.convalidated` is false for them, and
  `pg_get_constraintdef` ends with NOT VALID (psql's `\d` shows it).
- As in PostgreSQL:
  - a column's constraint may not be NOT VALID (42601);
  - UNIQUE and PRIMARY KEY may not be (0A000);
  - CREATE TABLE's table constraints take it and are valid.

**RENAME CONSTRAINT** renames:
- a CHECK;
- a foreign key;
- a UNIQUE, with its index;
- the key.

Errors: 42704, 42710, and 42P07 for an index's name taken.

**Notices.** lexdb sent none.
- `notice` keeps a statement's notices in the store's memo under its
  session: the executor knows its session only as `Txn.sess`.
- The wire sends them as NoticeResponse before the statement's
  CommandComplete or ErrorResponse (`sendNotices`).
- A statement run again on a conflict drops its first try's.
- TDS sessions drop them: SQL Server sends none of these.

Each has PostgreSQL's text and SQLSTATE (42701 for ADD COLUMN IF NOT
EXISTS, 42P07 and 42P06 for the IF NOT EXISTS of relations and schemas,
00000 else). The forms:
- ALTER TABLE IF EXISTS, DROP COLUMN IF EXISTS, ADD COLUMN IF NOT EXISTS,
  DROP CONSTRAINT IF EXISTS, DROP IDENTITY IF EXISTS;
- USING INDEX's rename, a drop's cascade;
- CREATE TABLE, CREATE TABLE AS, CREATE INDEX, CREATE SEQUENCE and CREATE
  SCHEMA IF NOT EXISTS;
- the IF EXISTS of DROP TABLE, INDEX, VIEW, SEQUENCE, SCHEMA, TYPE and
  ROLE, of ALTER INDEX, VIEW and SEQUENCE.

**DETAIL and HINT** are now fields of `DbErr`, sent as their own (lexdb
folded them into the message: lexdb-gaps.md 2.4). They are given to:
- duplicate keys and unique violations ("Key (a)=(1) already exists.");
- foreign key violations;
- NOT NULL's "Failing row contains (...)";
- GENERATED ALWAYS's DETAIL and its HINT "Use OVERRIDING SYSTEM VALUE to
  override.";
- "could not create unique index", which CREATE UNIQUE INDEX gives now
  too;
- a drop refused for what depends on it.

`DbErr.toStr()` appends the DETAIL. Other errors still fold theirs.

**Sequences:**
- `ALTER SEQUENCE ... RENAME TO` and `SET SCHEMA`, and ALTER TABLE's on a
  sequence. Its id, so its values, stays. Its column's default follows it,
  and so do defaults naming it as text (PostgreSQL binds them by OID). An
  owned sequence moved to another schema is 0A000.
- `DROP SEQUENCE a, b`.
- A sequence read as a relation: `SELECT last_value, log_cnt, is_called
  FROM s`, its one row made by the executor (`seqRelation`, `seqState`).
  - last_value and is_called are PostgreSQL's: the last value given by any
    session, or after setval(..., false) or RESTART the next, not called.
    Not used since the store opened, it is the last value written, as
    PostgreSQL's after a restart.
  - log_cnt is the values left of the block written ahead, plus one. That
    is PostgreSQL's for a sequence's first 32 values after its start, and
    differs after (lexdb's blocks are 32 values, PostgreSQL logs 33).
  - INSERT into one is 42809.
- `nextval('app."Mixed"')`: a quoted part is folded too, as lexdb matches
  every name folded (design/lexdb-tds.md L6). So `nextval('app.mixed')`
  finds it as well, where PostgreSQL's does not.
- `setval(pg_get_serial_sequence('"t"', 'c'), ...)`, Django's sequence
  reset: a call of literals is bound at the statement's start under the
  name it gives (`SERIAL_MARK`). setval took only a literal name before.
- Defaults show `nextval('s'::regclass)`, and `pg_get_indexdef(oid, 0,
  true)` PostgreSQL's pretty form (the table unqualified when on the path,
  the predicate without its outer parentheses), as psql's `\d` reads them.

**Overflow.** Sequence arithmetic on user-supplied numbers stopped the
server (9.116) in more places:
- an increment of nearly 2^63 against a bound of the other sign
  (`increment by -9223372036854775807 minvalue 1`);
- a block's last value, an increment times the steps;
- setval's value less the increment.

Every distance is now `span(hi, lo)`, capped at the largest integer, and a
sum or product is made only once it is known to be within the bounds. The
smallest bigint, `-9223372036854775808`, is now taken as an option (its
digits alone are past the largest; it was 42601). exec_altertab has these
cases, as PostgreSQL answers them.

**Cost**, on real files, 1M rows `(a int, b text, c int, d int)` with an
index on c and no key, a the rows' numbers shuffled, best of two (the
server alone, other benchmarks held off by a lock):

| | lexdb | PostgreSQL 18 (3 workers) |
|---|---:|---:|
| `ADD PRIMARY KEY (a)` | 5.20 s | 0.144 s |
| the key dropped again | 4.76 s | 4 ms |
| `ADD PRIMARY KEY` on a key in the rows' order | 3.66 s | |
| CREATE TABLE AS of the same rows, for comparison | 3.55 s | |
| CREATE UNIQUE INDEX on a, for comparison | 1.79 s | |

- **Not comparable work.** PostgreSQL builds an index beside its heap.
  lexdb rewrites the table and its indexes, about a CREATE TABLE AS and a
  CREATE INDEX.
- **Where the time goes:** the sorts of the rows' keys and of the index's
  entries are 37% of it (string compares through a closure), and the
  commit of 2M writes most of the rest.
- **Memory:** the server's peak resident memory rose from 450 MB to 810 MB
  over the first ADD and DROP. The transaction holds its writes until its
  commit (lexdb-gaps.md 2.4).
- **After it:** the first statement on the table pays for freeing the old
  trees' pages (66 ms for 200K rows). ALTER COLUMN TYPE's rewrite does the
  same.

**Checked.**
- **exec_altertab:** 444 statements generated from PostgreSQL 18 by
  `gen_pg.py altertab`, all the same. Each form above with its errors and
  its catalog effects: `pg_constraint`, `pg_index`, `pg_indexes`,
  `information_schema.table_constraints`, `key_column_usage` and
  `columns`' identity fields, `pg_attribute.attidentity`,
  `pg_get_serial_sequence`, `pg_sequence`. Also psql's `\d` queries, taken
  with `psql -E`, for the tables changed, and blocks rolled back.
- **exec_rekey**, what the generated test cannot see:
  - the notices and the errors' DETAIL and HINT;
  - the store's trees, as many after ADD, DROP and a rollback;
  - column leaves at the first checkpoint after the rewrite;
  - a reopen after ADD and after DROP (a new row's hidden key past the
    numbered ones), an ALTER rolled back;
  - 60 crashes of the simulated disk around ALTERs that add and drop the
    key between inserts and blocks rolled back. After each the table is as
    its last commit left it: every committed row, the key as the last
    ALTER that returned made it, lookups by key and index, a duplicate
    refused.
- **The whole-server crash test:** its load drops log's key and adds it
  again, while the other connections write.
- **Changed for this:** exec_dropcol (a key column's drop now drops the
  key), exec_seq (serial over rows), exec_alter and exec_check (forms no
  longer 0A000), exec_unique; and exec_join, exec_retype, exec_fkey and
  exec_fkaction, whose errors now carry a DETAIL.
- **Runs:** the suite (132), also with `LEXDB_COLCHECK=1`; crash.py, 6
  rounds in each I/O mode; replica.py; a replica following ADD and DROP by
  hand.
- **Planted, each caught:**
  - the new tree's layouts not given to the store (leaves of rows);
  - the hidden key's sequence not set after the rows (a duplicate key
    after a reopen);
  - indexes not made again for a new key (wrong lookups, "an index entry
    without its row" after crashes);
  - the old tree kept (the trees' count);
  - the key's DROP not seen.

**Different from PostgreSQL, or not done:**
- A key change rewrites the table: tens of times PostgreSQL's time (above).
- Columns filled over rows go in key order on a keyed table: PostgreSQL's
  is physical.
- PostgreSQL 18 lists NOT NULL constraints in `pg_constraint` (contype n):
  lexdb lists none.
- A key's index name is a relation's name only against its own table: a
  new relation may take another table's key's name.
- On INSERT the key is checked before the unique indexes: where a row
  breaks both, PostgreSQL may name the index first (the same SQLSTATE).
- log_cnt as above. RESTART still takes effect at once, even in a block
  rolled back (9.43).
- Generated (computed) columns, and OWNER TO a role that does not exist,
  are left out, as asked.

### 9.118 Bulk loads compared; doubles parsed by Eisel-Lemire

The user asked how lexdb's COPY compares with PostgreSQL's and with SQL
Server's bulk copy, since fast batch ingestion matters most to them.

**What SQL Server clients cannot do.** The TDS endpoint has no bulk load:
neither `INSERT BULK` nor the BulkLoadBCP packet (type 7). So `SqlBulkCopy`,
`bcp` and SSIS fail against lexdb.

**Measured** (2026-11-13). The client was psql's `\copy` for lexdb and
PostgreSQL 18, and `bcp -c` for SQL Server 2022. Each figure is the median of
3 runs. The commits were made durable with each server's default settings, on
data directories without copy-on-write. SQL Server ran in a container with its
database in SIMPLE recovery; it is a reference, not a tuned figure. The
scripts and results are in `~/Work/lexdb-bench/saved/results/2026-11-13-copy/`.

| 1M rows unless said | lexdb (peak RSS) | PostgreSQL 18 | SQL Server bcp |
|---|---:|---:|---:|
| narrow: int key, int, text | 1.23 s (309 MB) | 0.55 s | 1.11 s |
| wide: 12 columns of mixed types, 174 MB | 5.15 s (619 MB) | 1.96 s | 3.19 s (2.67 s with TABLOCK) |
| wide, with 2 secondary indexes | 9.49 s (1.16 GB) | 4.49 s | 7.04 s |
| wide, no key | 6.63 s (649 MB) | 1.40 s | 2.15 s |
| narrow, 10M rows | 14.3 s (3.0 GB) | 5.93 s | 10.3 s |
| narrow, 10M rows, `batch_rows 1000000` | 16.1 s (668 MB) | | |

lexdb took 2.2 to 4.7 times PostgreSQL's time. A load runs on one thread and
is bound by its CPU. Profiling the wide load showed the time spread thin:
- turning text into values (`coerce`), led by:
  - doubles, 16% (the runtime's exact parser, with its big integers, for
    every value);
  - uuids, 9%;
  - dates and times, 6%;
- splitting lines (`textRecord`), 9%;
- the allocator and reference counts, about 10%;
- for a table with no key, the commit's validation (`Db.validate`), a
  further 7%.

The narrow load's time went to each row's own work: `insertOne`, the tree
descended twice, map lookups.

**Doubles: the runtime's parser.** At the user's direction, Lemire's
fast_double_parser algorithm (Clinger's fast path, then Eisel-Lemire) was
written again in the native runtime's `flt_parse`, ahead of the exact path,
which stays as the fallback. It is described in design/native.md section 2,
with how it was checked: 18.5M texts, all the same as Python's correctly
rounded `float()`. Parsing alone became 17 to 23 times faster.

`math.bitsOf` and `fromBits`, which lexdb uses to store and read every
double, were loops of halving or doubling. They are now one move of the bits,
through a runtime helper in each runtime.

The TDS and TNS codecs had their own copies of those loops, written before
math had any:
- `tds.bitsOfFloat` and `tds.floatOfBits`/`floatOfBits32`;
- the same three functions in `tns`;
- `math.fromBits32Int`.

Their callers include the endpoint's `float` and `real` results and every
stored `real`. They now go through math, and give the same results:
400,000 random bit patterns and the edge cases were compared against the
old code on both backends.

| lexdb, 1M rows | before | after |
|---|---:|---:|
| wide | 5.15 s | 4.56 s |
| wide, no key | 6.63 s | 5.88 s |
| wide, 2 indexes | 9.49 s | 8.77 s |
| narrow (no doubles) | 1.23 s | 1.24 s |

**Not yet done**, in the order proposed:
1. Each row's own work in COPY:
   - each field parsed straight into its column's kind, not first into a
     text value then coerced;
   - uuids;
   - rows' buffers reused;
   - a load in key order appending to the last leaf, without descending
     the tree each time;
   - no validation of a keyless table's hidden ids at commit.
2. Lines parsed and rows encoded on 3 or 4 threads while one inserts.
   PostgreSQL's COPY uses one thread, so this is where lexdb could pass it.
3. A large load's memory bounded by default, without `batch_rows`'s cost.
4. TDS bulk load (`INSERT BULK`, BulkLoadBCP), on the same path.

### 9.119 COPY's rows made cheaper

After 9.118, at the user's go-ahead: each row's own work in COPY, profiled
with call graphs (`perf --user-callchains` against the native symbol map)
on the wide load of 9.118. Each change below is general: INSERT, the wire's
parameters and casts take the same paths.

**Text read at once.**
- `textRecord` finds the next delimiter, newline, carriage return or
  backslash with `strings.indexOfAny`, 16 bytes at a time, instead of
  testing each byte (10% of the load before, 3% after). The four bytes are
  made once per COPY (`CopyRd.stops`).
- **Dates and timestamps** in the ISO form a dump writes,
  `YYYY-MM-DD[ T]HH:MM:SS[.ffffff][Z|+-HH[[:]MM[:SS]]]`, are read by
  `lexdb_time.fastTs`. It needs a 4-digit year and every part in its plain
  range (no 24:00, no leap second, at most 6 fraction digits); anything
  else goes to the general parse, as before, errors included. Before,
  every value was trimmed and lowered to look for words like `today`, its
  era and zone looked for with copies, then parsed: 11% of the load, now 3%.
  Checked against the general parse on 105,000 texts (random parts in and
  out of range, every separator, fraction length and zone form, eras,
  words), with UTC and America/New_York: the same values and the same
  errors.
- **uuids** in their canonical form (36 characters, lower case) are taken
  as they are, checked through a 256-byte table (`HEX_LOW`), instead of
  rebuilt through a buffer and five concatenations; `uuidBytes` uses
  `HEX_ANY` and one array.
- **Doubles**: `lexdb_float.parse` reads a plain number (a digit, sign or
  point first, a digit or point last) without trimming and lowering it,
  and makes its error message only on an error (before, every value built
  it, used or not).
- `intDigits` (a numeric's digits before its point, for `numeric(p,s)`)
  counts the coefficient's digits and adds the exponent; before, it made
  the number's text and searched it.

**Rows encoded at once.** `encFixed` no longer makes the table's place
kinds per row to compare with its layout (`kindsFit` compares in place),
and writes the row into one array sized first, with no side arrays of
words, bits and parts.

**Hidden keys.** A table without a primary key (9.88) is keyed by its
hidden column's sequence.
- Its rows are not looked for before they are put: no SQL can name the
  column, so a key is never given, only taken from the sequence. The read
  cost a descent per row, and a read set the commit validated (7% of the
  keyless load).
- The statement takes the sequence's values in runs (`nextRun`): up to
  `want` at once from the block written, a block at least that large when
  one is needed. `Upsert` holds the run (`ridNext`, `ridLeft`), and the
  size doubles from 1 to 1024 (`ROWID_RUN`), so a one-row INSERT still
  takes one value. Before, every row took six memo operations and a lock
  (15% of the keyless load). Values reserved and not used are skipped, as
  PostgreSQL's cached sequence values are.
- The hidden key's values no longer set `currval` and `lastval`, which
  PostgreSQL, having no such key, never sets.

**Measured** (1M rows, `\copy`, median of 3, as 9.118):

| | 9.118 before | 9.118 after | 9.119 | PostgreSQL 18 |
|---|---:|---:|---:|---:|
| narrow | 1.23 s | 1.24 s | 1.21 s | 0.55 s |
| wide | 5.15 s | 4.56 s | 3.15 s | 1.96 s |
| wide, 2 indexes | 9.49 s | 8.77 s | 7.43 s | 4.49 s |
| wide, no key | 6.63 s | 5.88 s | 3.42 s | 1.40 s |
| narrow, 10M rows | 14.3 s | | 12.8 s | 5.93 s |

The wide load is now as fast as SQL Server's bcp (3.19 s). What is left is
spread thin: the store's put and the commit (14%), the key's read (8%),
reference counts and allocation (about 10%), `insertOne` itself (7%). The
narrow load is mostly the store's: the commit's puts (28%) and the key's
read (14%).

**Next, not built:** parsing and encoding on several threads, which the
user wants to discuss first (a narrow parallel primitive in the language
with its own heap per worker, or worker processes for COPY alone); a
large load's memory bounded by default; SQL Server bulk load over TDS (in
progress, design lexdb-tds).

**Tests:** the suite passes (132), and with `LEXDB_COLCHECK=1`; the crash
test (with and without io_uring) and the replica test pass. The crash test
showed an older intermittent failure, on main too (9.120).

### 9.120 A statement on the live tree meets a layout newer than its table's

The crash test failed about one run in five of `--rounds 4`, always in an
even round: during the load, several workers' `delete from log where id =
X` failed with XX001, "a row's layout number". After a restart the rows read
back whole.

**The cause.**
- **Two moments.** A statement outside a block that writes (UPDATE, DELETE,
  INSERT, a locking SELECT), and a block's UPDATE, DELETE and INSERT, read
  the live tree, not a snapshot (9.16). They read the table's catalog row
  when they are planned, and its rows as they run.
- **Turns.** A long statement lets other sessions run every 0.1 ms (9.15).
  One of them may meanwhile commit an ALTER TABLE that adds or drops a
  column, which makes a new layout (9.50). Rows then appear in that layout:
  the session's own inserts, other sessions' inserts, and leaves a
  checkpoint converts (9.114). The long statement's table lacks the layout,
  and `layOf` fails. 9.114 listed this under "not done".
- **Why the crash test's deletes were long.** Round 1 drops log's primary
  key and round 3 adds it back (9.117). If round 3 is killed before worker
  0 gets that far, the next even round deletes by id on a table with no
  key. Each delete is then a scan of the whole table, about 50 ms.
  - Worker 0's ALTER (operation 300) comes while nearly every other worker
    is inside such a scan, so 8 to 10 of them fail together, once each.
  - In a kept failing run, log had no primary key in the failed round 4.
  - A trace showed the deletes beginning 2 to 11 ms before the ALTER's
    commit. They failed 50 ms later on rows of layout 2, with a table of
    two layouts (0 and 1), before any leaf had been converted.

**Nothing was lost.** The statement's read of the catalog row is noted
(9.16). The ALTER changed that row, so the statement's commit would fail
with 40001, and outside a block it would run again. The error simply came
first.

**The fix.**
- **A conflict, not corruption** (`execIn`). Suppose a statement fails with
  XX001, its transaction reads the live tree, and what it has read has
  changed since. `Store.liveStale` checks that last part with `validate`,
  as a commit does. The error is then a conflict (40001), as the commit
  would be. Corruption in a statement whose reads are still current is
  reported as before.
- **Run again outside a block** (`runStmt`). A conflict found while the
  statement runs is now retried, like one its commit finds: up to 10 tries.
  It is not retried for a COPY whose data was read as it came or that
  committed batches, nor for a statement whose rows already went out.
  `unstore` already failed this way when a large value's chunks changed
  under a live read; it is now run again too.
- **In a block** the statement fails with 40001, as the block's commit
  would.
- **The table is not read again mid-statement.** Once its catalog has
  changed, the statement must not commit, whatever it read.

**Tests.** New `exec_layoutrace` uses a table of 60,000 rows with no key.
Outside a block, it runs a DELETE by id and then an UPDATE, each while
another session adds a column and inserts a row in the new layout. Then it
runs a DELETE in a block the same way.
- **Before the fix:** XX001, all three.
- **Now:** the DELETE and the UPDATE run again (DELETE 1, UPDATE 1). The
  updated row has the new columns' defaults, in the latest layout. The
  block's DELETE fails with 40001.
- **Planted:** without the conversion, XX001; without the retry, 40001
  outside the block.

**Crash test.** On this machine the failure had become rare: 25 runs of
`--rounds 4` on the code before the fix all passed. So the client now makes
the race likely. Workers other than 0 delete every other row by `id + 0 =
X`, which no index serves, so the delete scans the whole table on the live
tree while worker 0's ALTERs land.
- **Before the fix,** with that client: 7 of 8 runs of `--rounds 4`
  failed, in rounds 2, 3 and 4. Round 3's DROP COLUMN makes a layout
  too.
- **With the fix:** 25 runs and 12 with `LXL_URING=1` all pass, as do 12
  rounds with and without `LEXDB_COLCHECK=1`. The replica test passes.

The suite passes (133), also with `LEXDB_COLCHECK=1`.

### 9.121 MERGE, one statement for PostgreSQL, T-SQL and Oracle

MERGE is built once and read in three dialects. The parser has three front ends in one function (`P.merge`, `P.mergeWhen`
in `lexdb_sql.lxl`; each branch is `p.tsql`, `p.ora` or neither); the planner and the executor (`merge` in `lexdb_exec.lxl`)
are shared. `Stmt.kind` is `S_MERGE`: the target in `table` (its alias in `alias`), the source in `from[0]` (a table, a
subquery, `(VALUES ...)`, a CTE, DUAL), ON in `where`, the WHEN clauses in `merges` (`MergeClause`: which rows it is for,
an optional condition, UPDATE / DELETE / INSERT / DO NOTHING, Oracle's `DELETE WHERE`), RETURNING (T-SQL's OUTPUT) in
`items`, T-SQL's TOP in `limit`, and the dialect in `mdialect` (it picks the errors and what a deleted row shows).

**How it runs.**
- **One join, read first.** The source and the target are joined on ON as one query: the source first, so its rows come
  out in its own order (the order identity values and sequences are taken in); the join is INNER, LEFT (clauses for source
  rows with no target row), RIGHT (BY SOURCE clauses only) or FULL, by the clauses given. Every row is read before any is
  written (the snapshot); the target rows read are locked as UPDATE's are.
- **Then each row, in order.** A row with a target row is MATCHED (or BY SOURCE if the source side is all NULL and the
  statement has such a clause); a row without one is NOT MATCHED. The first clause of that kind whose condition is true
  is the action. UPDATE, DELETE and INSERT are `updRow`, `delRow` and `insertOne`, the code of the three statements, so
  constraints, foreign keys, identity (also T-SQL's IDENTITY_INSERT and PostgreSQL's OVERRIDING), defaults, sequences,
  CHECKs and the Oracle door's empty-string and identifier rules are theirs. lexdb has no triggers.
- **A target row changed twice** is an error, only when it is really changed: PostgreSQL 21000 for UPDATE or DELETE;
  SQL Server 8672 for two UPDATEs, or an UPDATE and a DELETE (two DELETEs of a row are one, and count once);
  Oracle ORA-30926 for two UPDATEs (a clause's WHERE that leaves a row alone counts nothing).
- **Row counts.** PostgreSQL's command tag `MERGE n`, n the rows inserted, updated and deleted (not DO NOTHING's);
  T-SQL's the same as its row count; Oracle's rows merged, a row updated and then deleted by DELETE WHERE counting once.
- **RETURNING and OUTPUT.** PostgreSQL 17's `RETURNING` with `merge_action()` (both the target's and the source's
  columns; a deleted row shows its old values); T-SQL's `OUTPUT` with `$action`, `inserted.c` (NULL for a deleted row),
  `deleted.c` (NULL for an inserted one) and `deleted.*`. (`#old` now has its argument's type and name, so `OUTPUT
  deleted.c` of an UPDATE is typed and named as c.)
- **The statement is one.** Any error undoes it whole, in a block or outside one (as an INSERT's).

**Dialect rules checked against the servers** (suites below):
- PostgreSQL: WHEN [NOT] MATCHED [BY SOURCE | BY TARGET] [AND cond], DO NOTHING, DEFAULT VALUES, OVERRIDING, WITH, a
  clause that does not fit is 42601; MERGE into a missing table 42P01.
- T-SQL: the semicolon is required (10713); at most one clause per action in each kind (10714), a clause with no condition
  last in its kind (5324); INSERT in a MATCHED or BY SOURCE clause 10711, UPDATE or DELETE in NOT MATCHED 10710; 109,
  110 and 213 for the wrong number of values; 8102 for an identity column in SET; TOP (n) takes the first n joined rows;
  `WITH (HOLDLOCK)` and the other hints are read and ignored.
- Oracle: ON must be in parentheses (ORA-00969), at least one clause (ORA-02000, "missing WHEN keyword" and its kin for
  DELETE alone, INSERT in WHEN MATCHED, a clause twice, BY TARGET); the two clauses in either order; `UPDATE SET ... [WHERE]
  [DELETE WHERE]` (the DELETE WHERE reads the row as updated); `INSERT ... [WHERE]`; ORA-38104 for a column ON names
  in SET; ORA-38101 for the target's column in INSERT's values; ORA-32795, ORA-32796 for identity; ORA-01407 for a NULL
  into a NOT NULL column by UPDATE; in an UPDATE clause a name both tables have is the target's, in ON it is ORA-00918.

**Tests** (answers recorded from PostgreSQL 18.6, SQL Server 2022 CU27 and Oracle Database Free 23ai):
- `exec_merge` (gen_pg.py merge, 140 queries): an upsert, conditional clauses, DO NOTHING, DELETE, subquery, VALUES,
  CTE and aggregate sources, 21000, a failed insert undoing the rows before it, NULL keys, a table without a key,
  identity, serial and sequence defaults, OVERRIDING, DEFAULT, BY SOURCE and BY TARGET, RETURNING with merge_action(),
  constraints and foreign keys, BEGIN/ROLLBACK/COMMIT, privileges per action, the errors.
- `tds_merge` (gen_mssql.py merge, 128 batches): the same, with OUTPUT, $action, TOP, IDENTITY_INSERT, 8672 and its
  exceptions, the clause rules (5324, 10710, 10711, 10713, 10714), @@ROWCOUNT, TRY ... CATCH.
- `tns_merge` (gen_oracle.py merge, 87 answers; the generator has new kinds `t` and `u`: statements run in a
  transaction that is rolled back or committed): the Oracle forms above, and its errors.
- By hand: python-oracledb binds, executemany with arraydmlrowcounts, MERGE in an anonymous block with SQL%ROWCOUNT, and
  psql's extended protocol with RETURNING, all as for INSERT.

**Not done; differences.**
- MERGE into a view: PostgreSQL merges into an automatically updatable view; lexdb's views are read-only (0A000).
- PostgreSQL 18's `RETURNING WITH (OLD AS o, NEW AS n)`; `MERGE TOP (n) PERCENT`; T-SQL's `OUTPUT ... INTO` and `OPTION`.
- A source row of all NULLs that matches a target row, in a statement with a BY SOURCE clause, reads as unmatched.
- The statement's CMD in T-SQL's DONE token is 0xC6, a guess (the row count is right).
- Oracle's ORA-30926 text has no rowid; Oracle's ORA-14359 for DELETE WHERE over duplicate source rows is ORA-30926 here.
- INSERT's `WHEN NOT MATCHED` clause is evaluated per source row, so with a duplicate key in the source its second row
  fails on the unique key, as in all three servers (error 23505, 2627, ORA-00001).

### 9.122 MATCH_RECOGNIZE, row pattern recognition in all three doors

`FROM item MATCH_RECOGNIZE (...)` (SQL:2016 R010, Oracle's syntax and semantics) is built once and read in three doors; the
design and its as-built notes are in lexdb-match-recognize.md (section 12). The parser (`P.matchRecognize`) turns the
clause into a wrapper subquery in FROM: `Stmt.mr` holds the `MatchRec`, the input is its one FROM item, and the planner and
executor treat it as any FROM subquery (joins, CTEs, views, LATERAL, nesting and GROUP BY over it work through existing
code). `planMatch` rewrites DEFINE and MEASURES into slots (`#mrnav`, one per navigation, aggregate, CLASSIFIER or
MATCH_NUMBER) and `execMatch` sorts and partitions the input rows and searches each partition. The matcher is
`lexdb_match.lxl`: the pattern is compiled to a program of SPLIT, JMP, VAR, BEGIN, END and MATCH with quantifiers
unrolled, and run on an explicit stack in preference order (never recursion over rows); where every DEFINE reads only its
own row a memo of failed states makes a search O((splits + variables) x rows); a history-dependent DEFINE is bounded by the
session setting `max_match_steps` (10,000,000 per start row, 54001; 0 none). Each step and each output row takes
`Run.tick` (turns, statement_timeout), the memo and the output rows count against max_statement_mem. Tests: `match_vm`,
`exec_mrparse`, `exec_mr`, `exec_mrlimits`, and `tns_mr`, `exec_mrdoors`, `tds_mr` (163 cases each, recorded on Oracle
Database Free 23ai by gen_mr.py from mr_cases.txt).
A LATERAL input (and Oracle 12c's CROSS APPLY and OUTER APPLY) resolves outer references in the Oracle door as in the PostgreSQL door, an
extension on Oracle, which raises 62521; tests in `tns_oracle` and `exec_mr`. In the Oracle door a qualifier naming no FROM item is
ORA-00904 (was 942).

### 9.123 Test options: --unsafe-no-sync and --cache-mb

Built for the fast per-worker test servers of lexdb-gaps.md 2.7.

- **`--unsafe-no-sync`** (tests only): no fdatasync and no fsync. There are two places that sync, both in
  `lexdb_disk.lxl`: `File.flush` (fdatasync: log commits, checkpoint and data file) and `Fs.syncDir` (after a create,
  rename or remove; the log segment switch, the spare file and the checkpoint all go through them). With the flag
  (`lexdb_disk.setNoSync`, one module variable, set in `main` before anything starts) both return at once. Data is still
  written with pwrite, so a clean stop and restart keeps everything, and so does a SIGKILL of the process (the kernel
  keeps its page cache); only a power cut or kernel crash can lose or tear it. The simulated `Fs` is untouched: its
  flush is the model of durability, so `store_crash`, `disk_sim` and `tests/lexdb/crash.py` still test with syncing on
  (crash.py does not pass the flag). A warning line goes to stderr at start. Workers of `--replicas` are forks, so they
  inherit the flag, and `--replica` takes it too (a replica writes its own files); no combination is refused.
- **`--cache-mb N`**: the cache budget, 1 to 1,048,576 MB; anything else (zero, negative, not a number, or too big to
  parse as an integer) exits 2 with a message, so the `N * 1048576` can never overflow. The default is a quarter of the
  memory, 128 MB at least (`opts0`), which is where "cache 4 of 11987 MB" came from. The option beats
  `LEXDB_CACHE_MB`, which is now checked the same way (it used to ignore 0 and could overflow).
- **Measured** (btrfs, one psql session running a file, 2,000 autocommit single-row INSERTs into a table with a primary
  key; then 500 pairs of INSERT and TRUNCATE; two runs each, they agreed within 1%):

  | | default | `--unsafe-no-sync` |
  |---|---|---|
  | 2,000 autocommit INSERTs | 1,275 to 1,287 ms (0.64 ms each) | 136 to 139 ms (0.07 ms each) |
  | 500 INSERT + TRUNCATE pairs | 639 to 641 ms | 67 ms |

  About 9.4 times faster.
- Tests: `tests/lexdb/nosync.py` (stand-alone, like crash.py and replica.py): bad `--cache-mb` values refused, the
  warning, the stop line's budget, a clean stop and restart keeping the rows (after a TRUNCATE too), and a supervised
  master with a replica under the flag.

### 9.124 The log in a directory of its own: --log-dir

`lexdb DATADIR --log-dir LOGDIR` keeps the write-ahead log segments (`log.N`) and the spare (`log.spare`) in LOGDIR,
and only `data.lxdb`, the lock and the replication socket in DATADIR, so the log's fsyncs can go to another device and a
full data disk does not stop the log (lexdb-gaps.md 2.6, which also records the decision against tablespaces). LOGDIR
(and its parents) is made when DATADIR is new. It is fixed when the database is made: it is required at every later
start, and for `--replica` and `--replicas` too (the option is a module variable set before the workers are forked, so
each worker has it). The copy-on-write flag (9.61) is set on LOGDIR as on DATADIR.

- **Code.** `Db` has `logFs` beside `fs`; the segment open and switch (`openSeg`), the checkpoint's removal and
  renaming of old segments, and recovery's `replay` use it, and the follower's `Fol.fs` is the log's. `Fs.syncDir` is a
  method of the `Fs` it is called on, so a create, rename or remove of a segment syncs LOGDIR and never DATADIR.
  `--unsafe-no-sync` (9.123) is a module variable of `lexdb_disk`, so it covers both. `open`, `run` and `openReplica`
  keep their signatures (log in the data `Fs`); `openSplit`, `runSplit` and `openReplicaSplit` take the second `Fs`. The
  simulation is made of two `Fs` (two `lexdb_disk.sim`), crashed separately.
- **The start-up check (`checkLog`).** DATADIR has a file `logdir` when it was made with a log directory: plain text (a page padded with zeros until 9.125; both read the same),
  `lexdb-logdir 1`, a random 128-bit id in hex, and the directory's path (for messages only). LOGDIR has `logid`: `lexdb-log 1` and
  the same id. Both are written to a temporary name, flushed and renamed (so never half written). At every start:
  - DATADIR has `logdir` and no `--log-dir`: refused, naming the directory to give;
  - DATADIR has `logdir` and `--log-dir`: LOGDIR must have a `logid` with the same id, else refused ("missing or is not
    this database's" when there is none, "belongs to another database" when the id differs). LOGDIR is not made, and
    the path is not compared, only the id, so a log directory moved or mounted elsewhere is fine and a copy of another
    database's is not;
  - no `logdir` and `--log-dir`: if DATADIR is new (no segment, and a missing or empty `data.lxdb`) a database is made:
    LOGDIR is made if missing, refused when it holds any `log.<digits>` (whatever the number) or `log.spare`, or any file but `logid` (a log of some other database,
    which would be replayed from its start), then `logid` is written, then `logdir`; otherwise (a database made without
    the option) refused, "start it without --log-dir". A crash between the two writes leaves a `logid` and no segment, which the next start replaces;
  - no `logdir` and no `--log-dir`: nothing changes, one `exists` call; a directory made without the option has no
    new file in it, and existing directories keep working.
  A replica runs the same check but never makes anything. Under `--replicas` a refusal ends the master worker with exit
  code 3; since 9.126 the supervisor does not restart it but stops at once (it used to retry until "the workers ended too often").
- **Not done.** The two directories are not locked separately: the lock is DATADIR's, and two databases cannot share a
  LOGDIR (the second is refused: it has a log), but a log directory is not locked against a stray server on a copy of
  DATADIR with the same id. ENOSPC on either directory is tested since 9.126 (lexdb-gaps.md 2.6).
- **Tests.** `tests/lexdb/run/store_logdir.lxl`: the refusals on simulated file systems, and 90 crashes of two
  `Fs` with the segments only in the log one and the data file only in the other. `tests/lexdb/logdir.py` (stand-alone,
  like `nosync.py`): real processes, the segments in LOGDIR and none in DATADIR, restart and restart after SIGKILL, every
  refusal above (also a moved-away log directory), a plain directory with no new files, `--replica` and `--replicas` with
  `--log-dir` and a replica refused without it, and `--unsafe-no-sync` with it.

### 9.125 The page file always through the page cache

Decision (2026-11-14): `data.lxdb` is opened without `O_DIRECT` for the master, replicas and followers alike. The numbers
are in 9.69 and 9.70: equal to `O_DIRECT` when the data is cached, faster on misses up to 8 clients, about 9% slower at
32 clients with an 8 MB cache before the lazy-leaf change (9.70's later sections).

- **Removed.** `LEXDB_PAGES` (the environment variable is no longer read, so setting it does nothing), `Options.bufferedPages`
  and its plumbing (`openFollowerHow`'s flag, the test `Options` literals), and the `Fs.open` of the page file in `openIn`,
  `openFollowerHow` and `audit`. The reads of the page file are the inline `fs.pread` of 9.69.
- **Kept.** Log segments stay `O_DIRECT` (`Fs.open`, `fs.preadDirect`): the log is written once and read at recovery and
  by followers, and its flush is the commit. `Fs.openBuffered` is now the page file's open (and the marker files').
- **Marker files.** `logdir` and `logid` (9.124) are plain text with no padding, written and read through the buffered open
  (`File.writeText`, `File.readText`; the tmp file is removed first so a stale longer one cannot leave a tail), still
  written to a temporary name, flushed and renamed. A file padded to a page by an earlier build is read up to its first zero byte.
- **Not measured, to watch.** A database larger than RAM (the kernel evicts pages the lexdb cache may want back); cold
  scans with the kernel's read-ahead (it may help or read pages the scan skips); memory held twice, the kernel's page cache
  and lexdb's decoded cache (`LEXDB_CACHE_MB` no longer bounds the RSS of the data); heavy writes filling the page cache
  (checkpoints write dirty pages that the kernel flushes in its own time, then `fdatasync`).
- **Tests.** The suite (156), `logdir.py`, `nosync.py`, `replica.py` and the crash test (20 rounds) pass; the crash test has
  one mode.

### 9.126 ENOSPC tested; the supervisor stops on a refused start

**A full disk (lexdb-gaps.md 2.6).** The simulated `Fs` has `limitSpace(n)`: all files together may hold n bytes (`-1`
lifts it), and a write or `grow` past it fails with errno 28 (`ioErr`: `pwrite: errno 28`, `fallocate: errno 28`, state
`S_IO`), as a full file system does; `usedSpace()` gives the bytes in use. `tests/lexdb/run/store_enospc.lxl` runs it for
the log (a new segment cannot be made) and for a checkpoint (the page file cannot grow). Behaviour, the same as for EIO:
- the failing commit (or checkpoint) returns the error to its caller; no crash, no hang; the commits acknowledged before it stay;
- the store is then **failed** (`Db.failed`): every later commit, checkpoint and also read returns the first error, even
  after space is added. It does not continue: **it needs a restart**. Closing it is clean;
- a restart with the disk still full opens and reads every acknowledged commit; a reopen after space is added (clean
  close, and after a simulated crash) holds exactly the acknowledged commits, none that failed, and takes new ones.
The real `Fs` passes the errno on as `ioErr(op, errno)`: the message is `pwrite: errno 28` (no text such as "No space left on
device"); not changed. `writeText` (the small marker files) does not check the limit.

**The supervisor does not restart a refused master.** A master that cannot start (`runMaster`: the lock held, the store
refusing to open, such as `checkLog`'s refusals, the bootstrap, a listener that will not bind) exits with `EXIT_REFUSED`
(3) under `--replicas` (1 as before without it: `START_FAIL`). `task.WorkerPolicy` has a new field `fatalCode`: a worker
that exits with it before `workerReady()` is not restarted, the others get SIGTERM, and `workers` returns `Err(GaveUp)` at
once; `lexdb` prints "the master was refused at start-up (see the message above): stopped, not restarted" and exits 1.
Crashes after serving keep the restart behaviour. A replica waiting for its master (`lexdb_repl.connect`) now ends its wait
on SIGTERM (it ignored it for up to 60 s). Tests: `logdir.py`'s two supervised refusals (exit 1 within seconds, the message once).

### 9.127 Dropped trees a snapshot loaded are freed whole; a log frame's length is checked

Found by reading while designing bulk deletes (lexdb-bulkdelete.md section 7), then confirmed by tests.

- **A page leak.** A snapshot that began before a DROP or TRUNCATE can read the dropped tree after it. The tree's slots not in memory at the drop were deferred with their heights (9.32); the snapshot loads one, `installOnly` gives its children slots, and once the snapshot ended `releaseSlot` freed only that node's page: the children's slots and pages were reached by nothing and never returned to the free list (`audit`: lost 107 to 179 pages of 747). `Deferred` has a `whole` flag, set by `applyDrop`; `releaseWhole` frees the loaded, unpinned children first (pinned ones have their own entries, after it in the list), then the node by `releaseSlot`. Test `store_dropsnap`: drop and truncate, a snapshot reading one path or a scan, `lost 0`.
- **The frame length.** `frame` wrote a batch's payload length as a u32, unchecked; a batch of over 4 GiB would be a frame recovery stops at, losing it and what follows. `commitLive` now refuses, before applying anything, a commit whose records (`recordsLen`) pass `FRAME_MAX` (2^32 less a page) with 54000 "transaction too large"; one that fits but not the batch pending waits for the writer to take it (on `ckptDone`, which the writer completes). `Store.setFrameMax` lowers the limit for tests: `store_framemax`.

### 9.128 The waiting SELECT is a suffix: WAIT n SECONDS

On 2026-11-14 the user changed 9.98's spelling. `WAITFOR (SELECT ...),
TIMEOUT ms` became the last clause of the SELECT, with a unit:

```sql
SELECT seq, subject, payload FROM events WHERE seq > $1 ORDER BY seq LIMIT 100 WAIT 30 SECONDS;
```

- Units `SECOND(S)`, `MILLISECOND(S)`, `MS`. The count is a whole number, a
  parameter, a T-SQL variable or one in parentheses; a missing count or
  unit, or a fraction, is 42601. There is no bare `WAIT` for the cap: any
  wait of 60 s or more is the cap.
- `wait` is not reserved. The parser takes it as the clause only where a
  number, parameter or variable follows (`P.waitAhead`); the implicit alias
  of a select item or a table skips it then, so `FROM wait w`, `AS wait`
  and a column called `wait` work.
- Statement level only (`P.waitSuffix`, after `select()`), in the three
  doors: PostgreSQL; T-SQL after TOP/ORDER BY; Oracle after `FETCH FIRST n
  ROWS ONLY`. Oracle's `FOR UPDATE WAIT n` is not taken for it (a locking
  SELECT in the Oracle door leaves `WAIT` to be the syntax error it was).
- One spelling in every door: `WAITFOR (SELECT ...), TIMEOUT ms` is a
  syntax error in all three (42601; ORA-900 over TNS; 102 over TDS). T-SQL
  kept it as an alias at first; the user asked the same day for the doors
  to agree, and the `waitfor` statement went from the parser. (`WAITFOR`
  stays in T-SQL's list of statement starts, so it is never an implicit
  alias; `WAITFOR DELAY` is not supported, as before.)
- Same shape rules (0A000), semantics, Describe, plan cache and row
  description: `waitMs` still holds the count, and `waitMul` the unit.

**Tests:** `exec_waitfor` (every case moved to the suffix; each unit and
its timing, a parameter, `wait` as a name, the errors, the old form refused, T-SQL's
suffix), `tns_wait` and `tds_wait` (the old form refused in each).

### 9.129 Bulk delete measured: range delete, purge of 10M rows, stall, replica, batch_rows

Stage 9 of [lexdb-bulkdelete.md](lexdb-bulkdelete.md), items 1 to 5 of its
section 6. Stages 1 to 6 and 8 are built (stage 7, the foreign-key cascade,
is parked); this section only measures them.

**How it was run.**
- Native `lxlc`, `LXL_NOCACHE=1`. Copies of `ldata` (w, d, t, plus a new
  `w2` with the primary key only, filled from `w`: 1M rows, id 1 to
  1,000,000) and of a new events table, each in a `chattr +C` directory; a
  fresh copy for every run. Default options: the cache is 11,987 MB on this
  machine (a quarter of the memory), `lexdb_range_delete` is on by default,
  so "off" is `SET lexdb_range_delete = off`. `max_statement_mem 0` in the
  runs of items 2 to 5, so the row path is not stopped by it.
- One benchmark at a time, median of 3 (the three were within 3% of each
  other except where a range is shown). Wall time is the client's round
  trip of one `DELETE` in an open psql session. Server CPU is the sum of
  the server's thread `schedstat`, as `dml.py` takes it (9.109).
- **Warm:** the table read first (`sum` over its columns). **Cold:** a server
  started on the copy after `sync` and `posix_fadvise(DONTNEED)` on the data
  file and the logs (`fincore` showed 0 pages resident), so the file is read
  from the NVMe. This is colder than 9.109's cold, which only restarted the
  server. No root, so nothing else was dropped.
- PostgreSQL 18 on port 55442 (shared_buffers 1 GB), on my own schema
  `bd9`, `max_parallel_workers_per_gather = 3`, `max_parallel_maintenance_workers = 3`,
  autovacuum off on the test tables. Warm only; cold was not measured
  for PostgreSQL. The schema was dropped afterwards.
- The delete is a range in the middle of the key order (`id between lo and
  hi`, centred), so it has two edges.
- Checkpoints: lexdb counts them at exit (`checkpoints` in its last line).
  The dropped list was empty after the checkpoint at shutdown in every run,
  so "checkpoints until `dropped` is empty" is **1** here (read from the
  data file's meta page, offset 88, after each run). The log of a range
  delete is 4 KB, far below the 32 MB that starts a checkpoint on its own,
  so on a running server that one checkpoint comes when the log grows or the
  server stops; the shutdown one was timed with the rest of the exit, not
  separately. Not measured: how long that checkpoint takes.

**1. w2, 1M rows of about 170 bytes, primary key only, `id` ranges.**

lexdb, wall ms (server CPU ms), range seen across the three runs:

| range | warm off | warm on | cold off | cold on |
|---|---:|---:|---:|---:|
| 1% (10,000 rows) | 21 (18) | **3** (1) | 22 (20) | **3** (2) |
| 10% (100,000) | 173 (169) | **3** (1) | 188 (183) | **13** (10) |
| 50% (500,000) | 852 (833) | **5** (2) [4 to 8] | 904 (880) | **47** (40) [46 to 49] |

| range | log written, off | log written, on | peak RSS off / on (warm) |
|---|---:|---:|---:|
| 1% | 208 KB | 4 KB | 128 / 117 MB |
| 10% | 2,052 KB | 4 KB | 243 / 117 MB |
| 50% | 10,256 KB | 4 KB | 745 / 117 MB |

(`Stats.logBytes`. RSS is the peak, `VmHWM`, of the whole server, which
holds the warmed table, 117 MB, in both columns; cold runs peak at 28 / 14,
152 / 22 and 694 / 29 MB.)

PostgreSQL 18, the same table (PK only, 102 MB), DELETE and then VACUUM
timed apart, wall ms (backend CPU ms), median of 3:

| range | DELETE | VACUUM | WAL written by the DELETE |
|---|---:|---:|---:|
| 1% | 4 (0) | 1 (0) | 1.6 MB |
| 10% | 34 (30) | 10 (10) | 16 MB |
| 50% | 158 (130) | 28 (30) | 80 MB |

What it says:
- The range delete takes 3 to 5 ms warm whatever its size (1% to 50%),
  against 21 to 852 ms for today's path and 4 to 158 ms (plus 1 to 28 ms for
  VACUUM) for PostgreSQL. At 1% PostgreSQL's DELETE is still slower than
  ours by little (4 ms to 3), at 50% lexdb on is 30 times faster than
  PostgreSQL's DELETE alone.
- The row path is 5.1 times slower than PostgreSQL's DELETE at 10% and
  5.4 times at 50% (as 9.109 found for `w2`: 349 ms for 190k rows against
  99), and writes an eighth of the bytes.
- Cold, what remains is reading the covered leaves' headers for the count
  (D1 of the design): 13 ms for 100,000 rows and 47 ms for 500,000, about
  100 ns a row (about 20,000 leaves, 2.3 µs each [estimate of the leaf count]). The drop
  itself reads no leaf. Warm, the count is from the cache.
- The result agreed with the row path in every run (count left 990,000,
  900,000, 500,000 and the same tag).

**2. A purge of the oldest half of 10M rows.**

`events (id bigint primary key, ts timestamp, user_id int, kind text,
payload text)`, 10,000,000 rows of about 80 bytes, loaded by ten INSERT ...
SELECT of 1M rows (55 s in all, peak RSS 1,625 MB). The data file is 765
MB; the data directory 986 MB with two 110 MB log files. Purge: `DELETE
FROM events WHERE id <= 5000000`, cold (as above), a fresh server for each
run; then the half is filled again (five INSERT ... SELECT of 1M rows, ids
10,000,001 to 15,000,000).

| | lexdb on | lexdb off | PG DELETE, then VACUUM | PG partitioned (10 of 1M), 5 dropped |
|---|---:|---:|---:|---:|
| the purge, wall | **496 ms** [493 to 497] | 6,860 ms | DELETE 1,907 ms; VACUUM 1,054 ms | **90 ms** (5 DROPs) |
| server CPU | 440 ms | 6,750 ms | 1,530 ms (DELETE) | |
| peak RSS during it | **37 MB** | **4,385 MB** | 727 MB (backend, DELETE); 1,078 MB (VACUUM) | 36 MB |
| log or WAL written | 4 KB | 102,540 KB | 864,750 KB | about 0.2 MB |
| file after the purge | 765 MB | 765 MB | 1,368 MB | 684 MB |
| file after refilling the half | **765 MB** | 765 MB | 1,475 MB | 1,369 MB |
| the refill, wall | 30.4 s | 30.3 s | 9.0 s | 9.9 s |

("Commit time" is the statement's wall time: the delete is one commit, and
its count and its subtree drops run in it; the off path's commit applies
5,000,000 deletes in a block.) PostgreSQL's sizes are the table with its
primary key (`pg_total_relation_size`); lexdb's data file holds the table's
tree only and 80 bytes a row against PostgreSQL's 137, so only the rows of
a column compare.

What it says:
- On, the purge is 14 times faster than the row path and 3.8 times faster
  than PostgreSQL's DELETE, 6 times with its VACUUM, and holds 37 MB, not 4.4
  GB. PostgreSQL's partitioned drop is 5.5 times faster than ours still: it
  unlinks five files and reads nothing; ours counts 5M rows' worth of
  leaf headers (440 ms of CPU), which is the price of an exact row count
  and a tag (D1). An unpartitioned lexdb table purges half of 10M rows in half a
  second where partitioning does it in 90 ms.
- The row path now holds about 880 bytes a row for 5M deletes (4,385 MB
  peak), not the 176 bytes a write that 9.84 gave; the rows were read whole
  and the allocator never gives memory back (9.99). At 100M rows that
  would be about 88 GB [estimate, linear]: this is why `batch_rows` exists.
- **Freed pages are reused in both lexdb paths:** after refilling 5M rows
  the file is the size it was (765 MB), with no growth; on and off agree.
  PostgreSQL's plain table stays 1,368 MB after DELETE and VACUUM (VACUUM
  does not shrink it: the free space is in the middle) and grew 107 MB when
  refilled. A partitioned PostgreSQL gives half of its space back at once
  and gets it again. lexdb's file never shrinks (2.4) but needs no more
  than it had.
- The loads: lexdb 30 s for 5M rows against PostgreSQL's 9 s (an INSERT ...
  SELECT with md5; not what this section is about, noted as it came with
  the refill).

**3. Stall: a client inserting at the tail during the purge.**

A second session inserting one row at a time (autocommit, `events` ids from
10,000,001) every 10 ms (100 a second), started 3 s before the purge and
stopped 2 s after; latency is the client's round trip. The purge is that of
item 2, cold. Three runs each:

| | before the purge | during, on | during, off |
|---|---:|---:|---:|
| inserts completed in the window | 301 in 3 s | 37 to 43 in 0.5 s | 266 to 269 in 7.1 to 7.3 s |
| p50 | 1.1 to 1.3 ms | 11.6 to 12.6 ms | 3.0 ms |
| p99 | 2.6 to 2.9 ms | 20.8 to 24.2 ms | 4.4 to 4.7 ms |
| **max** | 2.8 to 5.5 ms | 20.8 to 24.2 ms | **4,210 to 4,743 ms** |

What it says:
- Off: one insert waits 4.2 to 4.7 s, the commit of the 5M deletes, applied
  with the store's commit lock held. At 100 inserts a second that is about
  450 inserts that did not happen in the window (730 expected, 266 to 269
  made). The p99 hides it: it is one sample in 266, so read the max.
- On: no insert waits more than 24 ms. During the half second of the
  purge they are about 10 times slower than normal (the count's reads and
  CPU share the machine and the store with them), 12 ms a row, then back to
  normal at once (p99 after 2.6 to 2.9 ms).

**4. The replica's apply of the purge.**

`lexdb --replica` on the same data directory, a second process; the master
runs the purge of item 2, then inserts a row into a small table, `mark`;
the replica is polled (`select count(*) from mark`, every 2 ms) until the
row shows. Reported: from the purge's commit to the marker's being seen
(the marker's own commit is 1 ms on, 55 to 74 ms off, included). Three runs
each:

| | on (1 record) | off (5,000,000 row records) |
|---|---:|---:|
| the replica sees the commit | **3 to 4 ms** | 2,669 to 2,722 ms (median 2,706) |
| the master's purge | 487 to 513 ms | 6,939 to 7,003 ms |
| replica peak RSS | 611 MB | 1,420 MB |

The replica's peak includes a `select count(*) from events` run after, so
each is above what the apply took (start 13 MB); the difference between
the two (809 MB) is the apply of the row records. The replica's CPU for
the apply was not separated from that count and is not reported. In both
runs the replica then counted 5,000,000 rows, as the master did. Whether
the replica began applying before the master's commit returned was not
checked.

**5. Step 2: 5M rows deleted by a column that is not the key.**

`DELETE FROM events WHERE ts < '2026-01-01 13:53:20'` (ts is not the key
and not indexed: the row path, 4,999,999 rows, in the first half of the key
order), cold, `max_statement_mem 0`, three runs each:

| | one statement | `WITH (batch_rows 100000)` |
|---|---:|---:|
| wall | 7,754 ms [7,746 to 7,819] | **6,995 ms** [6,995 to 7,005] |
| server CPU | 7,610 ms | 6,725 ms |
| peak RSS | 4,990 MB | **712 MB** |
| commits | 1 | 50 |
| log written | 102,540 KB | 102,600 KB |
| checkpoints | 2 | 4 |
| rows left | 5,000,001 | 5,000,001 |

- Batching bounds memory (7 times less) and is 10% faster: each batch is
  committed and its writes let go, where the one commit applies 5M deletes
  at once. Its log is the same (60 KB more). The batches' reads do not make
  it slower: the cursor resumes at the key after the last row, so the
  whole is about one pass.
- It is not all or nothing: a failure after batch k leaves k batches
  committed (stage 8).
- The table is read from its key order here, because `ts` follows `id`; a
  predicate on a column that does not follow the key reads the whole table
  once whatever the batch size (the design's sparse case, tested in
  `exec_batchdml` at 20,000 rows), not measured at this size.

**Compared with the estimate.** The design expected a warm range delete to
commit in milliseconds, as a drop does (9.32: 1.5 to 13 ms for 105 MB), and
a cold one to be bounded by reading the leaves for the count. Measured:
3 to 5 ms warm for 1% to 50% of 1M rows; cold 3, 13 and 47 ms; for 5M rows
of 10M cold, 496 ms. The cost is linear in the leaves covered, as expected,
and about 100 ns a row.

**Nothing found wrong.** Every pair of runs (on and off) left the same
rows; the dropped list was empty after the shutdown checkpoint; the file
did not grow when refilled.

**Not done, and what is left:**
- PostgreSQL cold, and its checkpoints, were not measured; no parallel
  workers were used by a DELETE (they do not help one), VACUUM's were
  allowed 3.
- A checkpoint's time on a running server (the drop's walk, 256 internal
  pages at most each) was not separated from the shutdown's; with more
  than about 25,000 leaves covered it may take more than one. Not measured
  past 5M rows.
- The cost of the count (about 100 ns a row, cold) is the one thing a
  range delete still reads; a count kept per subtree would remove it, and
  is not planned.
- A delete scattered across the key order still leaves sparse leaves
  (leaves are never merged), and stage 7 (a range delete of a table others
  reference by foreign key) is parked: it takes the row path in batches.
- The scripts and raw results are in `~/Work/lexdb-bench/bd9/` (`py/`,
  `res*.jsonl`); the data copies were removed.

### 9.130 getMany reads ahead: a batch's missing pages read together

The drive measurements of 2026-11-15 (`~/Work/lexdb-bench/fio/RESULTS.md`)
showed this disk doing 9,900 random 4 KiB reads a second one at a time and
118,000 with 16 in flight, at about the same latency (101 against 135 µs).
`getMany` (9.107) read a batch's missing nodes one at a time: at a node to
load it loaded it (`load`, one page, parked) and went on from the root.

**Now** (`lookupAhead`): at a node to load, the later keys' paths are
followed through the nodes in memory, and the first missing node on each is
read with it by `loadMany` (32 reads in flight, pages in a row in one read),
as commits load their leaves. At most `LOOKUP_AHEAD` (64) nodes, and a 32nd
of the cache's budget as `runAt`; the probe stops `LOOKUP_GAP` (256) keys
after the last node it found. The keys are probed through the same
`fingerTo`, so the reads are what the lookups would have read, only sooner;
what is noted for serializable reads is unchanged (noting stays in the main
loop). A cold tree's first lookup still reads its root alone; the next
round reads the next level's nodes together.

**Measured** (`~/Work/lexdb-bench/la`: `cold.py`, bd_ob's w, d, t, a fresh
server per cold run, the data file evicted from the kernel's cache, 5 runs,
wall ms median; warm unchanged on all):

| Query, cold | Before | After |
|---|---:|---:|
| `idx_range1k` (w_b, about 1,000 rows) | 117 | 23 |
| `idx_range5k` | 263 | 71 |
| `idx_range20k` | 308-454 | 159-181 |
| `join_d_w` (1,000 lookups into w by key) | 105 | 21 |
| `idx_range50k` | 152-193 | 161-210 (+9%) |
| `in1000`, `join_t_w`, `corr_sub`, `pk_range100k`, `count(*)` | unchanged | |

- **The 50k range** reads nearly every leaf of w (23,330 pages both ways):
  each sorted batch's keys are about 23 leaves apart, and read one at a time
  the kernel's read-ahead brought in the leaves later batches needed. Read
  32 at a time they look random to it. Server CPU +7%, in the kernel (the
  user-space profiles are the same). A full scan is cheaper than either
  (`count(*)` cold 85 ms): the planner choosing it there is the better fix.
- **Not reached:** `IN` lists (`in1000`: 1,000 keys, read one at a time, not
  by `getMany`); lookups whose input batches hold few keys after a filter
  (`join_t_w`: about one key per batch of t); per-row subqueries.
- The suite passes (170).

### 9.131 The log written O_DSYNC: a commit is one write

The drive measurements of 2026-11-15 (`~/Work/lexdb-bench/fio/RESULTS.md`):
a 4 KiB `O_DIRECT` write then `fdatasync` took 561-577 µs; the same write
into an already-written file opened `O_DIRECT|O_DSYNC` took 198 µs (p99
272). The kernel makes that one write with FUA when no metadata changes,
with no journal or btrfs log-tree commit. The log writer wrote each batch's
frame and then flushed it (`segF.flush()`, `fdatasync`).

**Now:**
- `openSeg` zero-fills a new segment through the plain `O_DIRECT` handle and
  flushes it, as before (or takes the spare, already written), then reopens
  it with `Fs.openDsync` (`O_RDWR|O_DIRECT|O_DSYNC`). The writer does not
  flush that handle: a frame is durable when its write returns. A failed
  write fails the store, as a failed flush did.
- Only the real Fs: a simulated file is opened as before and still flushed,
  so the crash simulation keeps its model of what a flush makes durable.
- `--unsafe-no-sync` opens the segments without it (nothing synced).
- `LEXDB_LOG_DSYNC=0` restores the write and `fdatasync`, for comparison.
- **Durability** is O_DSYNC's guarantee: the data and the metadata needed to
  read it back are on stable storage when the write returns, on any file
  system. **The speed** needs the segment already written (it is) and a
  file system that overwrites in place: ext4, XFS, btrfs NOCOW (9.61). On a
  copy-on-write file each write is a full sync, about what the flush was.

**Measured** (pgbench 18.6, `-M simple`, autocommit single-row
`INSERT ... ON CONFLICT DO NOTHING` into a fresh table, 10 s per point, two
passes alternating; `~/Work/lexdb-bench/ds/run.sh`; the passes agree within
1%):

| Clients | write + fdatasync | O_DSYNC |
|---:|---:|---:|
| 1 | 1,545/s, 0.647 ms | 3,890/s, 0.257 ms |
| 4 | 3,265/s, 1.23 ms | 9,410/s, 0.425 ms |
| 16 | 12,600/s, 1.27 ms | 34,240/s, 0.467 ms |

- **Tests:** the suite (170), `logdir.py`, `nosync.py`, `replica.py`, and the
  crash test (20 rounds, SIGKILL and SIGTERM on the real disk) pass. A power
  cut is not tested here: that is the drive's FUA, which the kernel uses
  only where the drive reports it (`queue/fua`: 1 on both drives here).
- The checkpoint's page writes still end with `fdatasync` (one per
  checkpoint, many pages).

### 9.132 IN lists' keys read ahead (Store.warm)

9.130's read ahead reached only `getMany`'s callers. A list of primary keys
(`id in (...)`, an IN subquery's or an array's values) is a list of point
scans (`pathScans`), read key by key by `fetch`'s `get` in the row path and
in the batch loops (`batchLevel`, `eachOut`, `sortBatches`, `winBatch`).

**Now:** before such a list is read, `warmPoints` gives its keys to
`Store.warm`: the keys' paths are followed through the nodes in memory and
each round's missing nodes are read together (`lookupAhead`, `loadMany`),
as `getMany` reads them. `warm` reads no value and notes nothing, so what
the list's reads then give and note is as before, writes and locking reads
included. A failed store, a cancelled snapshot or a missing version ends it
quietly; the reads after it give the error.

**Measured** (`~/Work/lexdb-bench/la`, `cold.py`, on a settled copy of bd_ob:
every table vacuumed (column leaves) and checkpointed, a fresh copy per
build; cold, 5 runs, ms):

| Query | main | 9.130 | 9.132 |
|---|---:|---:|---:|
| `in1000` (1,000 keys scattered over w) | 132 | 132 | 57 |
| `idx_range1k` | 99 | 35 | 30 |
| `idx_range5k` | 354 | 80 | 80 |
| `join_d_w` | 93 | 23 | 23 |
| `idx_range20k` | 144 | 193 | 194 |
| `idx_range50k` | 208 | 229 | 226 |

The dense ranges (20k and 50k rows) are the cost model's (optimizer 45).
A note on method: bd_ob's tables were written before column leaves, and
scans convert leaves as they read them (9.114), so a copy's layout changed
as the benchmark ran (the file grew 169 to 191 MB, and cold reads on it
slowed by up to 4 times). Cold benchmarks need a settled copy.

The suite passes (170).

### 9.133 Bulk loads and commits against PostgreSQL and SQL Server, again (2026-11-15)

9.118's comparison run again at 478d49f6 (after `exp/copy-fast`, 9.130 to
9.132 and optimizer 45), with its scripts and data
(`~/Work/lexdb-bench/saved/results/2026-11-15-refresh/`: `copy_run.sh`,
`bench.py`, `bcp.sh`, `gen.py`; the data files regenerated, identical by
md5 to 11-13's and to the copies in the SQL Server container). One run at a
time, the median of 3, load under 1. psql's `\copy` for lexdb and
PostgreSQL 18.6 (its own database, `bulkdb`), `bcp -c` for SQL Server 2022
CU27 in its container (database in SIMPLE recovery: a reference, not a
tuned figure). lexdb's wide load checked against PostgreSQL's: count, sums
of every numeric column, distinct counts, min and max, the same.

| 1M rows unless said | lexdb 11-13 | **lexdb now** (peak RSS) | PostgreSQL 18 | SQL Server bcp |
|---|---:|---:|---:|---:|
| narrow: int key, int, text | 1.23 s | **0.55 s** (268 MB) | 0.58 s | 1.17 s |
| wide: 12 columns of mixed types, 174 MB | 5.15 s | **1.48 s** (583 MB) | 1.79 s | 3.34 s (2.84 s with TABLOCK) |
| wide, with 2 secondary indexes | 9.49 s | **7.11 s** (1.18 GB) | 4.81 s | 7.40 s |
| wide, no key | 6.63 s | **3.29 s** (652 MB) | 1.39 s | 2.28 s |
| narrow, 10M rows | 14.3 s | **5.32 s** (2.57 GB) | 5.81 s | 10.86 s |

- lexdb is now level with or ahead of PostgreSQL on keyed tables (narrow
  0.95 ×, wide 0.83 ×, 10M narrow 0.92 ×) and about twice as fast as SQL
  Server's bcp. The serial fast path (lexdb-copy-fast.md) is most of it.
- **Behind:** with secondary indexes (1.48 × PostgreSQL; level with SQL
  Server) and with no key (2.4 ×). Both take the generic path: the fast
  path needs one integer primary key and no secondary index
  (lexdb-copy-fast.md, "When it applies").
- Peak RSS at 10M rows is still 2.6 GB (the load is one statement's
  transaction).

**Commits** (new here): pgbench 18.6 `-M simple`, autocommit single-row
`INSERT ... ON CONFLICT DO NOTHING` (`ins.sql`), 10 s, fresh table. Both
servers' data on NOCOW btrfs on the same NVMe (WD SN570, under LUKS), each
durable by its defaults.

| clients | lexdb (O_DSYNC log, 9.131) | PostgreSQL, `fdatasync` (default) | PostgreSQL, `open_datasync` |
|---:|---:|---:|---:|
| 1 | 3,843/s, 0.260 ms | 1,577/s, 0.634 ms | 1,573/s, 0.636 ms |
| 4 | 9,359/s, 0.427 ms | 3,354/s, 1.19 ms | 3,382/s, 1.18 ms |
| 16 | 33,976/s, 0.471 ms | 13,073/s, 1.22 ms | 13,079/s, 1.22 ms |

- lexdb's log before 9.131 (write, then fdatasync) gave 1,545, 3,265 and
  12,600: PostgreSQL's figures. The difference is the one FUA write.
- PostgreSQL's `open_datasync` changes nothing: its WAL writes are
  buffered, so each O_DSYNC write is still a full file-system sync. Its
  WAL is direct only with the developer setting `debug_io_direct = wal`
  (a restart; not tried). The setting was reset after the run.
- SQL Server's commit rate is not measured: there is no pgbench for TDS
  here.

### 9.134 Against PostgreSQL 18 again: pgbench, aggregates, loads (2026-11-15)

9.67's comparison (`bench/sock/vspg.sh`) run again at 478d49f6, in a new
work directory (`~/Work/lexdb-bench/vspg2`: both loaded afresh), 3 rounds of
10 s, the median of the rounds. **PostgreSQL is capped at 4 processes**
(the user's rule of 2026-11-13, now in the script): its service at 4 CPUs
(`CPUQuota=400%`) for pgbench, its parallel aggregates at a leader and 3
workers. 9.67 let it use all 16 CPUs and its default 2 workers, so its
many-client figures are not comparable (`PG_UNCAPPED=1` runs them so).
Every aggregate's results were the same on both, every round (checksums).

| pgbench, 1M rows | lexdb 9.67 | **lexdb now** | PostgreSQL now (4 CPUs) | lexdb / PG |
|---|---:|---:|---:|---:|
| point selects, 1 client | 94,700/s | **83,000/s**, 12.0 µs | 75,300/s, 9.1 µs | 1.10 × |
| point selects, 8 clients | 173,900/s | **138,500/s**, 7.2 µs | 327,100/s, 12.3 µs | 0.42 × |
| point selects, 32 clients | 172,300/s | **127,000/s**, 7.9 µs | 265,700/s, 15.0 µs | 0.48 × |
| updates, 1 client | 1,663/s | **3,713/s**, 70 µs | 1,641/s, 91 µs | 2.26 × |
| updates, 8 clients | 6,690/s | **17,630/s**, 34 µs | 6,765/s, 65 µs | 2.61 × |
| updates, 32 clients | 26,140/s | **41,100/s**, 24 µs | 26,360/s, 54 µs | 1.56 × |

(µs: server CPU an operation.)

| Query on t (1M rows), ms, best of 5 | lexdb 9.67 | **lexdb now** | PG one core | PG 4 processes |
|---|---:|---:|---:|---:|
| `count(*)` | 13.9 | **3.8** | 19.5 | 11.2 |
| 4 aggregates `WHERE n > 10` | 36.8 | **24.1** | 56.9 | 25.6 |
| `sum(v)` with three conditions | 42.2 | **25.6** | 46.3 | 21.7 |
| `GROUP BY g`, 3 aggregates | 47.4 | **38.1** | 84.4 | 35.6 |
| `GROUP BY n WHERE v % 2 = 0` | 35.1 | **28.7** | 59.6 | 35.5 |

| Load, 1M rows (INSERT ... generate_series) | lexdb 9.67 | lexdb now | PostgreSQL |
|---|---:|---:|---:|
| acct (2 ints) | 1.49 s | 1.22 s | 0.91 s |
| t (4 ints and a text) | 2.52 s | 2.55 s | 1.52 s |

- **Updates:** 2.3 to 2.6 times PostgreSQL's rate to 8 clients, 1.6 at 32
  (the O_DSYNC log, 9.131), at 44 to 77% of its CPU an update.
- **Aggregates:** ahead of PostgreSQL on one core on all five (1.8 to 5.1
  times); against 4 processes ahead on three, level on one (`GROUP BY g`
  1.07), behind on one (three conditions, 1.18).
- **Point selects are 12 to 26% slower than in 9.67,** and not from
  today's changes: main before today (4979c256, heap without huge pages)
  and now give the same on the same data (81,400 against 81,100/s with one
  client, 132,100 against 130,100 with 8; two passes each). The change is
  between 9.67 (2026-11-11) and 4979c256, most likely column leaves
  (9.112: a point read decodes one row from a column leaf). Not bisected.
  One client is still 10% ahead of PostgreSQL; with many clients
  PostgreSQL's processes (4 CPUs) give 2.1 to 2.4 times lexdb's one loop.
- **Loads:** generate_series inserts are not the COPY fast path (9.133):
  PostgreSQL 1.3 to 1.7 times faster.

The output: `~/Work/lexdb-bench/saved/results/2026-11-15-refresh/vspg.txt`.

**With 3 replicas** (`--replicas 3`: lexdb's shape, 4 processes against
PostgreSQL's 4 CPUs). `vspg.sh` runs one lexdb process, and replicas serve
only the clients that connect to them (their shared port; nothing is
forwarded from the master), so the table above is one core's. The same
data, pgbench on the replicas' socket (`replicas.txt`):

| point selects | lexdb, 3 replicas | lexdb, master only | PostgreSQL (4 CPUs) |
|---|---:|---:|---:|
| 1 client | 75,200/s | 83,000/s | 75,300/s |
| 8 clients | 335,200/s, 8.9 µs | 138,500/s | 327,100/s |
| 32 clients | 365,400/s, 8.2 µs | 127,000/s | 265,700/s |

- **Mixed:** 8 clients updating on the master and 24 reading on the
  replicas, 10 s: 16,500 to 17,200 updates/s and 306,000 to 320,000
  selects/s together.
- **Lag:** after updates alone, a replica had every commit at the first
  look (0.4 s). After the mixed load, three times out of five every
  replica sampled was current within a second; twice the replicas were
  slow to answer and behind (about 20,000 updates behind for over 3 s
  once; nine one-row queries took 12.6 and 17.5 s to answer after two
  others). Not explained yet: a guess is the replicas reading a new
  checkpoint while serving.
- **A replica's scans are slow:** `select sum(abalance) from acct` (1M
  rows) 180 ms on a replica against 14 ms on the master, `count(*)` 156
  against 3.7. The replica reads through the follower's snapshot, which
  does not take the batches' column-leaf scans. For reports on replicas
  this is the gap to close.

### 9.135 Replicas: the log pushed, the delta in epochs (sub-millisecond lag)

The user's acceptance test for read replicas (2026-11-15): commits visible
on the replicas within 1 ms at p99, at about 17,000 updates/s on the master
and 300,000 selects/s on 3 replicas; replicas show only commits the master
has made durable. Same machine for now, the data directory shared.

**Measured before** (`~/Work/lexdb-bench/lag/probe.py`: a counter updated
on the master every 50 ms, read back on six replica connections; 9.134's
data, pgbench updates on the master (8 clients) and selects on the
replicas (24)): visible after p50 4.6 ms, p99 355 ms, max 1.08 s; idle
0.7 ms. A trace of the follower's steps over 5 ms (2,333 of them in 20 s):
- 97% reading the log back: each batch's frame read from its segment
  (`O_DIRECT`, a header page then the frame, and an `fstat`), 221 µs a
  batch, one batch after another. A replica applied at most about 4,500
  batches a second, and fell behind without bound when the master made
  more.
- taking up a checkpoint: `prune` rebuilt the whole delta, 9 to 14 ms for
  32,500 keys of which 120 to 155 were kept; evicting the freed pages
  0.6 ms; the meta page and its lists 0.4 ms.
- applying a write: about 0.5 µs.

**Now:**
- **The log is pushed.** The writer keeps each durable frame (`keepFrame`,
  up to 16 MB, `PUSH_KEEP`), as written. After each flush a replica's
  sender sends the frames it has not had (`F batch seg off len` and the
  bytes, one write for all of them), and the replica applies them from
  memory (`Follower.pushed`, `decodeFrame`), moving its log position on, so
  the log's files are read only to catch up: at the start, and when the
  frames it needs are no longer kept (a `D` line, as before, which also
  names a new checkpoint).
- **The delta is in epochs** (`Epoch`): one begins each time a base is
  adopted, writes go to the newest, and a key's version is its newest at or
  before the snapshot's batch in any epoch, newest epoch first. Releasing
  a base drops whole the epochs every kept base holds; the one straddling
  the floor keeps its older versions, which are what the base has or older
  than a later version, so they never show. A range delete marks the keys
  of every epoch (`keysIn`, `lastGone`).

**Measured now** (`probe2.py`: a thread per replica connection reads
without pause, so a delay is timed from the master's commit
acknowledgement to within one read; commits every 20 ms; three runs):

| ack to visible on a replica | p50 | p90 | p99 | p99.9 | max |
|---|---:|---:|---:|---:|---:|
| idle | 0.10 ms | 0.16 | 0.24 | 1.17 | 1.20 |
| mixed load (16,700 updates/s, 220,000 selects/s) | 0.26-0.32 ms | 0.37-0.44 | **0.54-1.10** | 3.5-72 | 4.3-72 |

(The first probe, reading the six connections in turn, gave p50 0.43 and
p99 1.09 with epochs, and p99 6.1 with the push alone: its own reads took
about 0.4 ms a round.)

**What is left: the master's checkpoint.** The slow commits are seen late
by all three replicas at once, about every 2 s. A trace of the master's
checkpoint: its encode runs in one critical section (`st.sh.with`, which
cannot yield), 65 to 70 ms for 2,168 pages (about 30 µs a column leaf,
lexdb-columns-study.md section 3), every 2 s at this rate. Nothing else
runs on the master meanwhile: not its commits (a 66 ms stall in their
latency too), nor the senders. Making that encode incremental is the next
step for both.

**Tests:** the suite (170, among them `follow_basic` twice, `follow_covers`
and `exec_replica`); `replica.py` (20 rounds: replicas killed and started
again 6 times, the master once, the supervised master with 2 replicas);
the crash test (10 rounds).

### 9.136 Checkpoints from a cut: the 70 ms stall gone; SQL CHECKPOINT

**Before:** a checkpoint encoded every changed node inside one `st.sh.with`,
which cannot yield, so nothing else ran on the master meanwhile: under
pgbench updates (16,700/s on acct's 1M rows) 62 to 75 ms every 1.8 s, in
the commits' latency (max 70 ms) and in what the replicas saw (9.135). A
trace of the critical section: `refit` 62 to 75 ms, the rest of the encode
0.5 ms, the lists 0.25 ms. Each update loosens a whole column leaf into
rows (about 500 rows), so each checkpoint encoded the whole table again,
2,170 leaves at about 35 µs each. Doing refit a step at a time does not
help: at this rate each leaf changes about every 125 ms, so most would be
loosened again before the cut.

**Now: a cut, then the encode while commits run.**
- **The cut** (`takeCut`, one `with`, 0.3 ms): a snapshot as of the last
  applied commit, which keeps the old version of any node a commit
  changes afterwards (as for a reader, `willChange`); the changed nodes,
  children first, with their slots' generations and the pages of their
  clean children; the trees' roots; the replay point, covers batch, next
  tree id; how many of `freeAfterNext`'s pages were freed before it (the
  later ones are the next checkpoint's: the image still names them) and
  the dropped subtrees then; the trees' layouts.
- **The leaves**, a step at a time: copy each leaf's cut version
  (`copyNode`, in a `with`), encode it outside (`encodeLeafK`, a pure
  function: leafBody's choice, and the packed node repack would make),
  install in a `with` (counters; a leaf not changed since the cut takes
  its packed form, as the encode did before), then yield. On a real disk a
  step is 2 leaves (about 0.1 ms, a query's turn); on `lexdb_disk.sim`,
  64, which keeps the tests' runs close to the atomic checkpoint they were
  set with (`setCutChunk` sets fewer).
- **The end** (`cutPages`, one `with`, 0.7 ms): pages given out, children
  first (a tree's leaves in key order, as before); the inner nodes encoded
  from their cut versions; a node made clean only when unchanged since the
  cut (`since <= cut`) and, an inner one, with no changed child; a node
  changed since stays changed, and the page it was given is freed after the
  next checkpoint, as markDirty frees a clean node's page. Then the lists
  and the meta page (`ckptLists`, shared with the old path), the snapshot
  ended.
- **A leaf that does not fit a page** (its rows, as columns or as rows, over
  a page: what refit cut) ends the try. The pass goes on to find all of
  them, refit cuts them (`refitAll`), and the cut is taken again. After
  `CUT_TRIES` (3), or when the snapshot is cancelled (`snapNodes`), the
  checkpoint is taken whole under one `with`, as before (`ckptLocked`).
- The ratio leafBody sampled for leafRoom is not sampled: before 9.136
  refit had made every leaf over a page a column leaf before leafBody saw
  it, so the sample was never taken. Sampling 2,000 leaves a checkpoint
  cost 15 ms and would have moved leafRoom's estimate.

**The par pool (opt-in, `LEXDB_CKPT_POOL=1`).** The encode is a kernel, so
it can run on `par.map`, with the main thread serving commits meanwhile;
the compiler had to accept it (`encodeConvK`, `encodeCheckedK`,
`colBodyRangeK`, `leafNodeBody`: no globals, no CRC reached). It is off
by default, for two measured reasons:
- once the pool has started, every `malloc`, and every string count change,
  in the whole process goes through the runtime's pool hooks (rt.c:
  `rt_heap_slow`, `RT_HOOK(dup/drop)`), not their inline paths: about 5 µs
  more CPU an update (13% unpinned, 5% pinned), more than the encode the
  pool takes away. Keeping the main thread's test inline in the runtime
  would remove it.
- pinned to the 4 cores a master and 3 replicas keep busy, the pool's
  workers preempt them: replica lag up to 33 ms. On 6 cores (2 spare) it
  was the better of the two (lag max 3.6 to 4.0 ms).
On `lexdb_disk.sim` the pool is never used, so a seed's run stays the same
(with it, `exec_hashagg`'s rows read varied between runs).

**SQL `CHECKPOINT`** takes one and waits until it is written (it did
nothing since 9.94): a superuser's, as PostgreSQL's (42501 otherwise); on a
replica, nothing. Tests settle a table with it (`exec_switch`).

**Measured** (the master alone on CPUs 0-3, pgbench updates from 4-7 and
12-15, 8 clients, 20 s, every commit's latency logged; two runs each):

| commit latency | p50 | p99 | p99.9 | max |
|---|---:|---:|---:|---:|
| before (518f8d9d) | 0.42 ms | 0.72-0.76 | 4.2-4.5 | **70** |
| a cut, steps of 8 leaves | 0.42 ms | 1.42-1.44 | 3.9-4.0 | 7.5 |
| a cut, steps of 2 leaves | 0.42 ms | 0.88-0.91 | 3.9-4.0 | 8.0-11.9 |
| steps of 2, after the owned-string migration (2026-11-23) | 0.43 ms | 1.33-1.37 | 3.7 | 9.8-11.0 |
| steps of 1 leaf (now, 2026-11-23) | 0.43 ms | 0.97-0.98 | 3.8-3.9 | 8.6-9.1 |
| checkpoints held off (`LEXDB_CKPT_KB` large: the floor) | 0.43 ms | 0.50 | 1.5-1.9 | 62 |

The migration made a leaf's encode slower, so two leaves' step held more commits past p99;
one leaf brings p99 back to 0.97 ms (and updates +1.5%). Under this load the store's own leaf
copies for kept versions (`copyNode` from `willChange`: every value's count raised, a version per
commit to a leaf before it is durable) are 9.7% of the server's CPU, the checkpoint 8.5%.

Steps of 8 (0.35 ms each) put the encode in more commits' way; 2 is a
query's turn. CPU an update, the same: 36.2 to 36.4 µs against 36.4 (on 6
cores). The checkpoint's work on the main thread is now about 64 ms a
checkpoint, spread: copies 12 ms, encodes 48, installs 4. Its locked
sections: the cut 0.3 ms, a step 0.1 ms, the end 0.7 ms.

The replica lag probe times from the master's acknowledgement, so the old
stall showed there only when it fell between an acknowledgement and the
push; it shows in commit latency, and in the probe's commits (978 in 20 s
against 997). With the master and 3 replicas pinned to 4 cores, lag p99 is
about 1 ms with either build, idle too (0.25 ms unpinned): four busy
processes and the kernel's I/O workers on four cores.

**What is left.** Each update still loosens a whole column leaf, and the
checkpoint encodes it whole again (35 µs for one changed row): encoding a
column leaf's changed rows into its columns, or updating it in place, is
what would shrink the 48 ms. The pool hooks in the runtime (above).

**Tests:** `store_ckptcut` (new): 20,000 rows changed by up to 400 commits
between a cut and its end, then a second checkpoint and a crash, every row
read back from the second image alone (simulated disk; a real disk in the
task and on the pool); the snapshot cancelled (the checkpoint taken whole);
rows grown past their leaves' estimate (cut again). Made clean too soon
(the `since` test or the inner nodes' test removed), it loses 6 to 56 rows.
`exec_privsx` (CHECKPOINT refused to a role); `exec_switch` (settled
by CHECKPOINT). The suite (171), `crash.py` 20 rounds, `replica.py` 12.

**The module split** (2026-11-15, `arch/deep-modules-2`). Three cuts,
each gated by the full suite (168) and `replica.py`:

- **Grammar out of the language model.** `lexdb_sql` keeps the values,
  types, expressions, columns, statements and their text;
  `lexdb_parse` gets the tokens, lexer, recursive-descent parser, T-SQL
  cursor and Oracle read mode. `lexdb_sql` no longer imports
  `lexdb_dialect`; the storage stack (`rows`, `cols`, `page`, `store`,
  `catalog`) imports the model only. A table type now carries the
  columns of its CREATE TABLE text, so the catalog no longer calls the
  parser.
- **Catalog tree and snapshot out of exec.** `lexdb_catalog` owns the
  table/view/sequence/enum/type codecs, the readers, the catalog-key
  scan that hides other sessions' temporary objects, the snapshot
  builder, and PostgreSQL's naming rules (`quoteIfNeeded`, `shownBy`,
  `fkAction`, `colList`, OIDs). The decoders take the expression parser
  as a function, so the catalog does not import the grammar. The
  snapshot takes a one-field `Naming` record (`exprText`); all three
  dialects share PostgreSQL's naming for now. Exec keeps forwarders.
- **Planner vocabulary.** `lexdb_plan` owns `Path`, `Bound`, `Look`,
  `Cmp`, `EqClass`, `BindCol`, `WayCand`, `Way`, `Est`, `Common`, `Fig`,
  the statistics estimates and the cost constants. The executor still
  builds and reads the representation; the path/join-order search and
  `Query`/`Level`/`Sel` are the next cut (they need value coercion and
  index-key encoding in a core home first).

Measured: the 35-query A/B against a binary built from current `main`
(same fresh data, 3 runs, CPU from schedstat) is a geometric mean of
1.003, median 1.0, worst query 1.04. The write path (`dml.py`) is within
noise. The earlier 1.19 reading was against a pre-heap-trim binary and
is not comparable.

Deliberately not attempted: the connection-time `Dialect` composition
(exec still imports seven dialect modules), the catalog DDL interface
and opaque table mutation, and the path/join-order search. The design
for those, and the parked storage/executor/cleanup work, is in
[lexdb-refactor-followups.md](lexdb-refactor-followups.md).

**One read view** (2026-11-15, `arch/deep-modules-2`). `Store.viewOf`
returns `View.Live`, `View.Snap` or `View.Repl`; every read operation asks
it once instead of repeating the follower/snapshot tests. The chosen view
drives `get`, `getMany`, `warm`, `scan`, `scanBack`, `scanLeaves`,
`countRange`, `noteRange` and `liveStale`. Internal-only frame, chunk and
CRC helpers became private; `Txn.isSnapshot` and `Follower.applied` were
unused and are gone. Store exports 141 → 134, lines per export 55.9 →
59.0. The 35-query A/B is 1.013 CPU geometric mean (median 1.011), inside
the 5% gate. The scan family is still five methods; one reader over a
`Sink` is the next cut.

**Session memo out of the store** (2026-11-15). The SQL layer's scratch map
(session user and settings, a sequence's block, the catalog binding) moved
to `lexdb_memo.Memo`, with its own lock; `Store` carries the handle and
never reads a key. The 35-query A/B is 1.017 CPU geometric mean (median
1.01), inside the gate.

**Locks, SQL payload, test hooks.** `lexdb_locks.Locks` owns the lock
table, waiters and deadlock walk; Store keeps `lockRow`, the wrapper that
manages `Txn.lockId/held`. `lexdb_session.SqlTxn` collects the SQL state a
transaction carries (path, session, planner mode, memory budget, zone,
deferred constraints); `Txn.sql` is a payload the store never reads, and
the import gate fails if it does. Test and diagnostic knobs (cache state,
counters, column/cut counts, hooks, frame/cut/read-drop limits, upgrade
budget, audit, segment and chunk names) are private functions behind
`Store.testHooks()`. Store's public functions went 126 → 91, lines per
export 55.9 → 72.1; suite 168, replica 12 rounds, A/B 1.010 CPU.

### 9.137 Replicas in every door

The user's feature (2026-11-22): read replicas (9.72, 9.73) serve the SQL Server and Oracle doors too. Each door
answers as its own product's read-only secondary does, and each routes read-only clients to them its own way.
Replicas on other machines stay parked.

**Flags.**
- `lexdb --replica DATADIR [ADDR ...] [--tds HOST:PORT ...] [--tns HOST:PORT ...] [--tcps HOST:PORT ...]`: the
  replica's own listeners, as the master's flags. They are opt-in per door: without them a replica serves pgwire only,
  as before.
- `lexdb DATADIR ... --replicas N [--replica-addr ADDR ...] [--replica-tds HOST:PORT ...] [--replica-tns HOST:PORT ...]
  [--replica-tcps HOST:PORT ...]`: the replicas' addresses for each door. By default they are each of the master's
  addresses for that door with the port one higher; a door the master does not serve, the replicas do not serve
  either. Every replica listens on the one port with `SO_REUSEPORT`, as `--replica-addr` does for pgwire.
- `--tns-ro-service NAME`: the Oracle read-only service the master redirects (below). By default it is `lexdb_ro` and
  `freepdb1_ro`, the two service names with `_ro`.

**A replica's doors answer as the product's read-only secondary.** Checked on the containers on 2026-11-22:
- PostgreSQL 19.0 (`lxl-pg19`, a streaming standby made in the container with `pg_basebackup -R`):
  - writes and DDL give 25006 "cannot execute INSERT in a read-only transaction", and so does CREATE TEMP TABLE;
  - `pg_is_in_recovery()` is true, `in_hot_standby` on, `transaction_read_only` on;
  - `default_transaction_read_only` is **off** (recovery does not change the GUC);
  - `BEGIN; SET TRANSACTION READ WRITE` gives 0A000 "cannot set transaction read-write mode during recovery";
  - `pg_current_wal_lsn()` gives 55000 "recovery is in progress";
  - `pg_last_wal_replay_lsn()` is the replayed position, NULL on a primary.

  lexdb's replica reports `default_transaction_read_only = on`. That is the user's decision, and a standby set up
  with it in postgresql.conf says the same. With it, libpq's `target_session_attrs=read-only` and `standby` both
  know a replica from ParameterStatus, without a query. The master now reports `in_hot_standby` and
  `default_transaction_read_only` (off) too, as PostgreSQL 14 and later do.
- SQL Server 2022 (`lxl-mssql`; one container cannot hold a readable secondary, so a database set with
  `ALTER DATABASE ... SET READ_ONLY` was the nearest check):
  - INSERT, UPDATE, DELETE, CREATE TABLE, TRUNCATE, CREATE INDEX, SELECT INTO a table and CREATE SEQUENCE all give
    3906, level 16, state 1, "Failed to update database "rodb" because the database is read-only.";
  - `DATABASEPROPERTYEX(db, 'Updateability')` is READ_ONLY;
  - `sys.databases.is_read_only` is 1 for that database, and 0 for master and tempdb;
  - `#temp` tables, `SELECT ... INTO #x` and table variables work: they live in tempdb.
- Oracle 23.26.3 (`lxl-oracle`; FREEPDB1 opened READ ONLY, then READ WRITE again):
  - DML, DDL, CREATE SEQUENCE and SELECT FOR UPDATE give ORA-16000 "Attempting to modify database or pluggable
    database that is open for read-only access." This is 23.26's text; older releases say "database or pluggable
    database open for read-only access". LOCK TABLE is accepted.
  - `v$database` says READ ONLY / PRIMARY there. No standby was built. Oracle's documentation gives a physical
    standby under Active Data Guard OPEN_MODE `READ ONLY WITH APPLY` and DATABASE_ROLE `PHYSICAL STANDBY`, and that
    is what lexdb's replica gives.
  - A read-only PDB refuses DML on a global temporary table (ORA-16000). An Active Data Guard standby allows it
    (temporary undo, 12c), and that is what the replica's Oracle door is meant to do (temporary storage, below).

**Routing read-only clients**, each door its own way:
- **A replica announces its doors** to its master on the replication link once it listens: a line `A door addr` for
  each listener (`tds`, `tns`, `tcps`). The master keeps the addresses in the store's memo while the link lasts.
  So routing never sends a client to a replica that is not serving, and it works for `--replica` by hand as for
  `--replicas N`. A replica on a wildcard host (0.0.0.0) is given with the host the client reached the master on.
- **SQL Server:** a LOGIN7 to the master with the read-only intent (TypeFlags 0x20, `ApplicationIntent=ReadOnly`) is
  logged in as usual. Its answer then carries ENVCHANGE 20 (routing: protocol 0, the port, the host) after LOGINACK
  and before DONE (MS-TDS 2.2.7.9), and the client connects there.
  - With no replica announced, the master serves the session itself, as SQL Server's read-only routing falls back to
    the primary.
  - A replica serves every login, read-only intent or not, like an availability group's `ALLOW_CONNECTIONS = ALL`.
- **Oracle:** a CONNECT to the master that names the read-only service is answered with a REDIRECT packet (type 5),
  as a listener does for a service a standby runs (Data Guard's role-based services).
  - The packet holds the replica's `(ADDRESS=(PROTOCOL=tcp)(HOST=h)(PORT=p))`, a NUL, and the client's descriptor,
    which the client sends again there (python-oracledb thin: `connection.pyx`).
  - With no replica announced, the master answers REFUSE with ERR=12514, as for a role-based service that runs
    nowhere.
  - A replica's listener serves both the plain and the read-only names.
- **PostgreSQL:** the protocol has no redirect. ParameterStatus (`in_hot_standby`, `default_transaction_read_only`)
  and `SHOW transaction_read_only` are the mechanism: libpq with a host list and `target_session_attrs`, and pgjdbc
  with `targetServerType=secondary`, pick a replica.

**Temporary objects on a replica.**
- PostgreSQL door: refused (25006), as on a standby.
- SQL Server door: `#temp` tables and table variables allowed.
- Oracle door: DML allowed on a global temporary table whose definition came from the master; creating one refused
  (ORA-16000).

The last two need a session's temporary rows on the replica to live outside the store's log, because the replica
has no writable tree. That is phase 5 below. Built for the SQL Server door; lexdb has no global temporary table
whose definition the master shares, so the Oracle door's part is the refusal alone (phase 5 as built, at the end).

**WAIT FOR LSN** (PostgreSQL 19, lexdb-new-features.md P4). PostgreSQL 19.0's grammar and errors, checked on
`lxl-pg19` on a primary and on the standby:
- The grammar is `WAIT FOR LSN 'lsn' [WITH (option [, ...])]`. The options:
  - `MODE`: `standby_replay` (the default), `standby_write`, `standby_flush` or `primary_flush`, quoted or not, in
    any case;
  - `TIMEOUT`: milliseconds as a number, or a text with a unit (`'10ms'`, `'1s'`). 0, or no TIMEOUT, waits for ever;
  - `NO_THROW`: a boolean, true when given alone.
- The errors in the options:
  - a negative timeout: 22023 "timeout cannot be negative";
  - `'abc'` as a timeout: 22023 `invalid timeout value: "abc"`;
  - a NO_THROW that is not a boolean: 42601 "no_throw requires a Boolean value";
  - an option twice: 42601 "conflicting or redundant options";
  - an unknown option: 42601 `option "foo" not recognized`;
  - a bad mode: 22023 `unrecognized value for WAIT option "mode": "bogus"`;
  - a bad LSN: 22P02.
- It gives one row with one text column, `status`:
  - `success`;
  - `timeout` under NO_THROW. Without it, 57014 "timed out while waiting for target LSN FFFF/00000000 to be
    replayed; current standby_replay LSN 0/050177C8";
  - `not in recovery`, under NO_THROW on a primary in a standby mode. Without it, 55000 "recovery is not in
    progress", HINT "Waiting for the standby_replay LSN can only be executed during recovery."
- `primary_flush` on a standby gives 55000 "recovery is in progress", HINT "Waiting for primary_flush can only be
  done on a primary server. Use standby_flush mode on a standby server." On a primary it waits for the flush.
- In a transaction that holds a snapshot (REPEATABLE READ and up) it gives 55000 "WAIT cannot be executed while the
  current transaction holds a snapshot". Every lexdb block is SERIALIZABLE.
- It is refused in a function or DO block (0A000), and it cannot be prepared (42601 at `wait`).

**lexdb's LSN** is the batch number, written as PostgreSQL 19 writes an LSN (`%X/%08X`). A batch is a group commit's,
the unit of the log that a replica applies whole.
- `pg_current_wal_lsn()` on the master is its durable batch.
- `pg_last_wal_replay_lsn()` and `pg_last_wal_receive_lsn()` on a replica are the batch it has applied.
- The three standby modes are one on a replica: a batch arrives durable, and is applied when it is received.
- So `pg_wal_lsn_diff` counts batches, not bytes.
- The values are text, as lexdb has no pg_lsn type.

**The other doors have no native equivalent**, and nothing is added to them:
- SQL Server has no statement a client calls to wait for an availability group secondary's redo. Its `WAITFOR` is a
  delay or a Service Broker receive.
- Oracle has none in SQL either. Active Data Guard's session setting `STANDBY_MAX_DATA_DELAY` makes queries wait or
  fail; it is not a statement.

**Phases**, in the brief's order:
1. this design;
2. listeners on replicas, the read-only errors, the role in each catalog, ParameterStatus and SHOW;
3. WAIT FOR LSN and the LSN functions;
4. routing;
5. temporary objects.

What was built is below.

**As built (phases 2 to 4, branch from main 282d828c).**
- **Listeners** (`cmd/lexdb.lxl`): `listenDoors` opens the TDS, TNS and TCPS listeners for the master and for a
  replica (with `SO_REUSEPORT` under `--replicas N`), and prints them as before. `--replica` takes `--tds`, `--tns`
  and `--tcps`. `supervise` gives the replicas `--replica-tds`, `--replica-tns` and `--replica-tcps`, by default the
  master's addresses one port up (`portUp`). A replica that cannot open a door's listener exits 1.
- **The role** (new core module `lexdb_standby`, 227 lines):
  - `readOnlyErr` gives a replica's refused write by the session's door: 25006, `TS3906`, or `ORA16000`. Exec's one
    refusal (`execStmt`, under its existing `st.follower()` test) calls it; the door is the session's memo key. A
    write found only at commit (a sequence's) is 25006 from the store, and the doors map it: `sqlNumber` 25006 to
    3906 with SQL Server's text, and `oraErr` gives ORA-16000 on a replica.
  - `standbySetting` gives `in_hot_standby`, `transaction_read_only` and `default_transaction_read_only` (exec's
    `setting`, and the wire's two new ParameterStatus messages at startup).
  - `CatView.replica` gives `sys.databases.is_read_only` and v$database's OPEN_MODE and DATABASE_ROLE; DATABASE_ROLE
    was NULL on the master and is now PRIMARY. DATABASEPROPERTYEX is folded by the parser, which has no store, so
    `lexdb_dialect.setReplica` (set by `bootstrap` of a replica's store, once per process) decides its
    Updateability.
  - `recoveryFn`: `pg_is_in_recovery`, `pg_current_wal_lsn` and its insert and flush forms, `pg_last_wal_replay_lsn`
    and `pg_last_wal_receive_lsn`, as session functions (`isSessFn`).
- **WAIT FOR LSN**: the parser makes it an S_SHOW of `lexdb_sql.WAIT_LSN`, with the LSN and the options in `names`,
  so it runs as SHOW does: outside a transaction, with one row, and with no new arm on a statement path. The
  statement-start `match` has a `wait` arm, last. `lexdb_standby.waitLsn` checks the options as PostgreSQL 19 does,
  then waits:
  - on a replica, on `Follower.waitApplied`: a promise per waiter, woken after `poll` or `pushed` applies batches,
    abandoned at `close`;
  - on the master (`primary_flush`), on `Store.waitChange`;
  - TIMEOUT by `task.within`.

  In a block it is 55000 (exec's `Session.waitLsn`).
- **Routing**:
  - The replica's link task sends an `A door addr` line for each of its listeners (`lexdb_repl.announce` through the
    link's outbox, `Outbox.doors`). The master keeps them in its memo while the link lasts (`setRoutes`, cleared when
    the link ends); `routeOf` picks one round robin by connection id.
  - TDS: `parseLogin` reads TypeFlags 0x20; `welcome` adds ENVCHANGE 20 after LOGINACK (`routing`), and the master
    then ends the session.
  - TNS: `connect` answers the read-only service with `redirect`: a REDIRECT packet holding the data's length, then
    a DATA packet holding the data, as python-oracledb reads them. With no replica it answers REFUSE 12514. A
    replica accepts the read-only names.
  - A wildcard host is replaced by the connection's local address.
- **Lexell's clients**:
  - lib/sqlserver takes `ApplicationIntent=ReadOnly|ReadWrite`, and `MultiSubnetFailover` (ignored);
  - lib/tds sets the intent (`login7Intent`) and follows one routing answer (`open`, `openOnce`, `routingOf`);
  - lib/tns follows up to three REDIRECTs (`open`, `redirectOf`), sending the descriptor they give.
- **Checked with real drivers** (2026-11-23):
  - .NET SqlClient 6.0.2 (the SDK 9.0 image), `ApplicationIntent=ReadOnly` to the master's TDS port:
    `DATABASEPROPERTYEX` READ_ONLY and an INSERT 3906 (class 16, SQL Server's text), so it was routed to the replica.
    `ReadWrite` got READ_WRITE. With the replica stopped, ReadOnly was served by the master.
  - python-oracledb 26.1 thin: `lexdb_ro`, `freepdb1_ro` and `FREEPDB1_RO` on the master's TNS port reached the
    replica (READ ONLY WITH APPLY / PHYSICAL STANDBY, an INSERT ORA-16000); `lexdb` reached the master. With no
    replica, DPY-6001 (ORA-12514).
  - psql 18 (libpq) with a host list of the master and a replica, in either order: `target_session_attrs=read-write`
    and `primary` picked the master; `standby`, `read-only` and `prefer-standby` picked the replica.
  - WAIT FOR LSN through psql against a replica and the master: every status and error of the list above.
- **Tests**:
  - `tests/lexdb/run/replica_doors.lxl` (in the suite): a master and a replica store in one process, the replica's
    pgwire, TDS and TNS listeners and the master's TDS and TNS, through lib/postgres, lib/sqlserver and lib/oracle.
    Per door it checks the errors, the role and the rows; then WAIT FOR LSN (a wait ended by a commit applied 100 ms
    later, the timeouts, the options' errors, in a block, on the master); then routing (none up, up, a wildcard
    address, at the replica, gone).
  - `tests/lexdb/replica.py`: the hand replica runs with `--tds` and `--tns`, and every round a write through each
    is refused (3906, ORA-16000) while t's rows match the master's. The supervised form runs with `--tds` and
    `--tns`: the replicas' doors one port up, libpq host lists by `target_session_attrs`, v$database on both, and
    the master routing ReadOnly logins and the `_ro` services. These are checked before and after the master is
    killed and started again. `tests/lexdb/doorsql.lxl` is its SQL Server and Oracle client.
  - The tests need `LXL_LIB` pointed at this tree's `lib` until the lib changes are on main, since lxlc takes its
    library from beside the compiler.
- **Not done:**
  - TCPS redirect is written (PROTOCOL=tcps, the `tcps` routes) but not tested.
  - `BEGIN READ WRITE` / `SET TRANSACTION READ WRITE` on a replica is not PostgreSQL's 0A000.
  - lexdb has no pg_lsn type, so the LSN functions give text.
  - A replica's sessions see READ_ONLY from DATABASEPROPERTYEX by the process flag; an in-process test with a
    master and a replica therefore sees READ_ONLY on both, and `replica_doors` checks `sys.databases` for routing.

**Phase 5, the plan (built: "As built (phase 5)" below): temporary objects on a replica.** Temporary tables are catalog rows and trees in the store,
logged like any (9.96), and a replica's store has no writable tree. So the T-SQL door's `#temp` tables and table
variables, and Oracle DML on a global temporary table, need storage on the replica that never reaches the log. The
plan:
1. **Store** (`lexdb_store`, replica mode): local trees, numbered from a range the master never uses, kept in
   memory for the session (a sorted map per tree, or a page-less B+tree from the existing node code). A commit
   whose writes are all to local trees, or to catalog keys in the session's `pg_temp_N` range, applies them there
   with no log record. Any other write is refused, as now.
2. **Reads**: `viewOf`'s `View.Repl` consults the overlay for local trees and for the session's temporary catalog
   keys (get, getMany, scan, scanBack, countRange). Snapshots and savepoints work through the transaction's own
   writes, as they do on the master.
3. **Exec**: a replica allows temporary DDL and DML in the T-SQL door (`#t`, `@t`), refuses them in the PostgreSQL
   door (25006), and in the Oracle door allows DML on a GTT the master defined while refusing `CREATE GLOBAL
   TEMPORARY TABLE` (ORA-16000). A GTT's per-session rows go to a local tree.
4. **Tests**: replica_doors' TDS and TNS sections (#temp tables, table variables, SELECT INTO #x, GTT DML, the
   PostgreSQL refusal), and replica.py's supervised doors.

Size: about two days. It is a storage-layer change, near the store work the user parked (2026-11-15), so it is left
for the user to schedule. (The user scheduled it on 2026-11-23, as a feature beside the store, not the parked
rewrite.)

**Measured** (base 282d828c and the branch, both `-O`, the base built from its own `lib`):
- **Point statements in process**: `LXL_HASH_SEED=1`, 20,000 prepared statements, instructions per statement, two
  rounds. Select 33,767 for the base against 33,767 and 33,768 for the branch; INSERT 226,049 for both; UPDATE by key
  210,238 for both.
- **Over the wire** (`icount6.sh`, points.sql 3 times, base and branch alternated twice). Without a hash seed:
  173,096 / 173,035 for the base against 173,125 / 173,231 for the branch. With `LXL_HASH_SEED=1` on the server:
  173,211 / 173,225 against 173,196 / 173,209, about 15 fewer. Cycles for the branch were 95,466 to 95,958, against
  95,626 to 96,802 for the base. L1 i-cache misses rose from 329 to 338 to 352 to 357 per statement, which is code
  placement (the instructions are level).
- **TPC-H SF1**: base and branch alternated twice, best of each. 8,869 ms for the base, 8,842 for the branch
  (0.997), and the checksums are equal on all 22. q5, q14, q15 and q20 were 2.2 to 3.2% slower in time, but their
  server instructions are equal to 0.01% (`iq.sh`: q15 2,632.7M against 2,632.8M), so that is code placement.
- **lexdb_exec** grew from 20,446 to 20,464 lines.

**As built (phase 5, temporary objects on a replica; branch from main 558f39f4).** The user's decisions
(2026-11-23): the PostgreSQL door refuses temporary tables (25006, as a standby); the SQL Server door allows
`#temp` tables, `SELECT ... INTO #x` and table variables, as a readable secondary does; the Oracle door allows DML
on a global temporary table the master defined and refuses `CREATE GLOBAL TEMPORARY TABLE` (ORA-16000). It is a
feature beside the store: nothing in the store's layout, the follower or the log changed.
- **The products** (2026-11-23):
  - SQL Server 2022 (`lxl-mssql`) and 2025 (`lxl-mssql25`): in a database set `READ_ONLY` (the nearest a container
    comes to a readable secondary), `replica_temp`'s 59 batches (two sessions') of `#temp` tables with indexes,
    identity and text keys, joins with the read-only tables, `SELECT ... INTO #x`, table variables, MERGE, TRUNCATE, ALTER, DROP, a
    rollback, a savepoint and the errors (2627, 8134, 208; 3906 for the read-only tables) give the answers lexdb's
    replica gives, on both versions. One difference was in the batch, not the replica: `ALTER TABLE #b ADD c` and
    an INSERT naming `c` in one batch is 207 on SQL Server (the batch is compiled before the ALTER runs) and runs
    on lexdb, on a master too; the test has them in two batches.
  - Oracle 23.26.3 (`lxl-oracle`), FREEPDB1 opened READ ONLY: INSERT into a global temporary table, ON COMMIT
    DELETE ROWS or PRESERVE ROWS, is ORA-16000, and so is `CREATE GLOBAL TEMPORARY TABLE`; a SELECT of one works.
    That is a read-only PDB, not a standby. From Oracle's documentation (Data Guard Concepts and Administration,
    "DML Operations on Temporary Tables on Oracle Active Data Guard Instances"): from 12c an Active Data Guard
    standby allows DML on global temporary tables, its undo kept in the temporary tablespace
    (`TEMP_UNDO_ENABLED`, on for a standby), while DDL, a GTT's creation among it, is ORA-16000 there as on a
    read-only database.
- **The store** (new core module `lexdb_tmpstore`, 295 lines; a section of `lexdb_store`, about 200 lines, which
  needs the store's own `Txn`, `TxWrite` and `Entry`):
  - `lexdb_tmpstore.Tmps`, kept in the follower's state (`Fol.tmp`; so the master has none): local trees, numbered from
    `LOCAL_BASE` (2^30; the catalog keeps a tree's id in 32 bits, and the master's trees count up from 1), and per
    temporary schema its catalog rows (the keys `lexdb_base.tempCatKey` gives as that schema's). Each is a sorted
    map in runs of at most 512 keys (a binary search over the runs and one in the run; a put moves at most a run).
    Values are kept whole, as a transaction's own writes are: no chunks for large values. One lock for all
    sessions.
  - Reads: the Repl arms of `getBaseIn`, `scanIn` and `scanBackIn` (every replica read reaches one of the three:
    `getMany`, `countRange`, `scanLeaves` and `scanRanges` go through them on a replica) test `len(t.tmp) > 0`, the
    session having a temporary schema, and only then call `tmpGet` / `tmpScan`. A session with none costs that
    test. `tmpScan` merges, in key order either way, the transaction's own writes and range deletes, the
    storage's entries (a chunk of 256 at a time, so f may use the store), and the follower's (none for a local
    tree; for the catalog without the schema's rows). Other trees go to the follower as before.
  - **The master's session of the same number.** Session numbers are per store, and the replica's catalog is the
    master's: the master's session 3's `pg_temp_3` rows are in it. So a replica session's own schema's catalog rows
    come from its storage alone (a get of one does not read the follower, a scan leaves the follower's out), and
    before the session has a temporary schema a `#name` is looked up in `pg_temp_0`, which no session has
    (`lexdb_exec.tempSess`). Before this a replica's T-SQL session could read the master's same-numbered session's
    `#temp` table.
  - Writes: `createTree` is unchanged: a replica's Db, whose trees are otherwise unused, counts its tree ids
    from `LOCAL_BASE` (`openReplicaIn`). A replica transaction ends in `repEnd`, which after its snapshot tests
    `len(t.tmp) > 0`: a session with a temporary schema goes to `tmpFinish`, which releases its row locks (a
    block's UPDATE and DELETE of a `#temp` table take them) and applies its writes to the storage when every one
    is to a local tree or a put or delete of a catalog row of the session's schema (`tmpCommit`): nothing logged,
    nothing checked (no other session reads them). Any other write fails as before (25006, which the doors give
    as 3906 and ORA-16000).
  - The hot functions (`getBaseIn`, `scanIn`, `scanBackIn`) have one line each in their Repl arm; `commit`,
    `commitAhead` and `createTree` are as on main. A first version tested `t.tmp` in `commit`'s replica branch and
    in `createTree`: equal instructions over the wire, 2% more cycles and 10% more branch misses (placement).
  - Savepoints, ROLLBACK and a statement's own writes are the transaction's (`Txn.writes`), as on the master.
- **Exec** (`lexdb_exec` 20,567 to 20,586 lines; `lexdb_standby` +31):
  - `execStmt`'s replica refusal lets through, in the SQL Server door, CREATE TABLE (and SELECT INTO), DROP,
    INSERT, UPDATE, DELETE, MERGE, TRUNCATE, ALTER TABLE and CREATE INDEX whose tables are all `#name`s (table
    variables are `#tv_name`: `lexdb_standby.mayWrite`). A write they make to anything else fails at the commit.
  - A temporary sequence (an identity column of a `#temp` table) on a replica keeps its values in the memo only
    (`tmpSeqOnReplica`): the sequences' tree is the master's.
  - `Session.close` on a replica drops the session's storage whole (`Store.dropTmp`), after the TDS door's own
    drops; RESETCONNECTION's new session starts with none.
  - The PostgreSQL door: CREATE TEMP TABLE, `SELECT INTO TEMP`, CREATE TEMP TABLE AS, `pg_temp.t`, CREATE TEMP
    SEQUENCE, in a block or not: 25006, as before.
  - The Oracle door: **no global temporary table comes from the master**, so nothing is allowed. lexdb's CREATE
    GLOBAL TEMPORARY TABLE makes a session's own temporary table, as PostgreSQL's does (9.96), gone at its
    session's end; no other session sees its definition, on the master or on a replica. DML on an Oracle-style
    GTT needs that GTT first: a definition in the master's catalog that every session sees, with each session's
    rows its own (ON COMMIT DELETE or PRESERVE ROWS), on the master as on a replica. That is a feature of the
    master's Oracle door (its catalog row, the lookup of a GTT's trees per session, ALL_TABLES' TEMPORARY and
    DURATION, the DDL rules such as ORA-14452), not of the replica, and is not built. Once it is, a replica
    session's rows of one would be local trees here, made at its first write. `CREATE GLOBAL TEMPORARY TABLE` on a
    replica is ORA-16000, as before.
- **Tests**:
  - `replica_temp` (new): session A's batches run in two replica sessions at once, one with `lexdb_batch` off and
    one on, compared ("same"); the expect lines are SQL Server 2022's (`LEXDB_MSSQL`; 2025 gives the same). A
    second session does not see A's `#a` and makes its own; the master's session of A's number has a `#m` that A
    does not see; the master commits while the sessions hold temporary rows and the replica, polled, joins the new
    row with A's kept rows; the storage empties as the sessions end. The batches cover 1,500 rows (several runs
    and scan chunks), a 100,000-character value, range deletes, backward scans and the transaction's own writes
    over the storage.
  - `replica_doors`: the PostgreSQL door's refusals of each temporary form; the TDS door's `#x`, a table variable
    and `SELECT INTO #y` joined with the replicated `t` (and an INSERT from `#x` into `t` still 3906); the TNS
    door's CREATE GLOBAL TEMPORARY TABLE ORA-16000 both ways, and the master's session's GTT not there (942).
  - `replica.py`: every round a `#temporary` copy of t joined back to it through the hand replica's TDS door; the
    supervised replicas' TDS door makes a `#temp` table with an index, a table variable and `SELECT INTO #y`, and
    their TNS door refuses CREATE GLOBAL TEMPORARY TABLE.
- **Not done**:
  - Oracle global temporary tables whose definition the master shares (above).
  - UPDATE STATISTICS on a `#temp` table on a replica is 3906 (S_ANALYZE is not let through).
  - A table variable whose batch ended in an error stays until its name is declared again, as on the master
    (`lexdb_tsqlparse.tableVariables`); on a replica its tree is in the storage until then or the session's end.
- **Measured** (base 558f39f4 and the branch, both `-O`):
  - In process, `LXL_HASH_SEED=1`, 20,000 statements, instructions per statement, two rounds alternated: the
    master's point select 123,966.2 against 123,966.2 (both rounds), INSERT 55,118,174.6 against 55,118,174.5 and
    .6, UPDATE by key 55,138,480.1-.2 against 55,138,480.1-.2: equal. A replica's point select (a master and a
    replica store in one process, the replica's session with no temporary objects): 130,443.1 against 130,469.1
    and 130,469.2, +26 (0.02%): the `len(t.tmp) > 0` test in the three Repl arms (+20; without them +6) and in
    `repEnd` (+4 to +6, whichever shape it took).
  - On the way: a second field in `Follower` (the storage's handle beside the follower's) made every
    `st.follower()` dearer: the master's select +12, INSERT and UPDATE +34, a replica's select +200. The handle
    is in the follower's state now.
  - Over the wire (`icount6.sh`, points.sql 3 times, base and branch alternated twice): with `LXL_HASH_SEED=1`
    on the server, instructions 173,183 / 173,185 against 173,189 / 173,211, cycles 101,839 / 102,019 against
    100,497 / 99,998; without, 173,126 / 173,186 against 173,308 / 173,096 (the spread of an unseeded run),
    cycles 104,322 / 102,900 against 102,932 / 99,875. Branch misses 377-385 against 395-399 a statement, L1
    i-cache 349-357 against 359-362, iTLB 112-114 against 139-142: placement; the cycles are lower.
  - TPC-H SF1 (`~/tpch-w/tp`, base and branch alternated twice, best of each): 8,965 ms against 8,903 (0.993),
    the checksums equal on all 22. q6, q14 and q15 were 1.6 to 3.2% slower in time at equal server instructions
    (`iq.sh`, two runs each: q15 2,639.29M / 2,639.24M against 2,639.19M / 2,639.03M; q6 1,581.3M and q14
    1,092.1M both): placement.
  - The suite: 329 tests pass; `replica.py` (12 rounds and the supervised form) passes.

### 9.138 Drivers with their defaults: pgjdbc's binary formats, cancel requests

The documentation work found pgjdbc failing with its default settings, and cancel requests ignored
(docs/lexdb/KNOWN-ISSUES.md, 2026-11-23). Both are on the wire path; the text path is unchanged.

**Binary formats** (`lexdb_pgbin`, a protocol module beside `lexdb_wire`). PostgreSQL's send and recv formats:
bool one byte; int2, int4, int8, oid and the reg types big-endian; float4 and float8 their IEEE bits; numeric its
base-10000 digits (ndigits, weight, sign, dscale, digits; NaN, Infinity); date the days and time, timestamp and
timestamptz the microseconds from 2000-01-01, as lexdb holds them (a date's infinity the int32 limits); interval
microseconds, days, months; uuid its 16 bytes; bytea its bytes; a one-dimensional array its header (dimensions,
null flag, element type, size, lower bound: 0 for int2vector and oidvector) and its elements; text, varchar,
char(n), name, "char", unknown and the types lexdb shows as text their bytes.
- Parameters: a binary one is read into its text form (`lexdb_pgbin.param`, which took `binParam` and `binArray`
  out of `lexdb_wire`), and `Session.paramVals` reads it as it reads a text one. pgjdbc 42.7 sends int2/4/8,
  float4/8, numeric, uuid, bytea and int/text arrays in binary; dates and times it sends as text with no type
  (`'10:01:30+01'` for a `time`: lexdb's time input now reads and ignores a zone after the time, as PostgreSQL's).
- Results: Bind's result format codes are kept on the portal only when one is 1 (`Portal.fmts`; `[]` otherwise,
  so a text portal is as before). Describe of such a portal gives its RowDescription with the codes
  (`lexdb_pgbin.rowDesc`, PostgreSQL's type lengths); Execute sends its rows through `runStreamedBin` (a copy of
  `runStreamed` whose closure calls `lexdb_pgbin.dataRow` / `dataBatch`) or `lexdb_pgbin.dataRows` for rows not
  streamed (INSERT ... RETURNING). The only test on the text path is one per Execute (`len(po.fmts) > 0`) and one
  per Bind's result codes (the loop that refused a 1 now notes it). A value not held as its column's type (a text
  in an int column) is coerced to it, then sent. A code other than 0 and 1 is 22023, as PostgreSQL's.
- pgjdbc after `prepareThreshold` (5 runs) Binds with every column it can read in binary as 1 (int, numeric, uuid,
  bytea, date, time, timestamp(tz), float, int/text arrays; interval and numeric[] stay text).
- Its `getObject` of a type outside its own table (interval, numeric[]) asks `TypeInfoCache`'s queries: they
  needed `current_schemas(bool)` (new: the search path, `pg_catalog` first when asked, as `name[]`) and
  `'pg_catalog.array_in'::regproc` (pg_type.typinput is now a regproc value: `array_in` 750 for an array, its
  name and 0 for another type).

**Cancel requests.** A StartupMessage is answered with BackendKeyData carrying the session's number (the
`pg_backend_pid()` it already had) and a random 32-bit secret, kept in the store's memo (`\0pgcancel\0n`, dropped
when the connection ends). A CancelRequest whose secret matches marks the session (`lexdb_base.askCancel`: a
process-wide list, SQL runs on one thread) and the connection is closed, whether it matched or not, as
PostgreSQL's. The running statement sees the mark where statement_timeout is seen, in `Budget.checkTime`, right
after the yield that let the request in (the only place it can have come in): 57014 "canceling statement due to
user request". The Budget knows its session through its deadline word (`Limits.deadline`, `Budget.deadline`,
`lexdb_pipe.deadlineWord`): the low 20 bits of the session's number always, and with statement_timeout the bit
`DL_SET` and the ms to stop at above them; without a timeout the word is the session's number as it is. A field of
its own cost the point select 42 instructions (`Limits.sid` 19, `Budget.sid` 23: a Budget is in every Run); the word
costs 1 (the session's number loaded where 0 was), which `Session.dword` takes back: the word without a timeout,
kept in the session (`setTimeout`), and -1 with one, so `limits()` is one load and a sign test (4 instructions where
main's was 5): point select, INSERT and UPDATE by key each 1.0 instruction fewer than main. Requests are kept and matched by those 20 bits: two sessions a
multiple of 2^20 apart, both running, could take each other's. A mark left when the session was idle (the statement
ended first) is dropped at its next Query or Execute, so it does not stop the next statement (PostgreSQL ignores a
cancel while it reads a command).
- What it stops: a statement that takes turns (rows looked at in the pipeline, batches); a WAIT, a commit or a
  page read in progress run on to their own end first.
- The SQL Server door's ATTENTION and the Oracle door's break are unchanged: they are read when the request ends
  (lexdb-tds.md; lexdb-oracle.md 13). Stopping a statement there needs the connection read while it runs (another
  task per connection); the mark above is what such a task would set.

**Tests.** `wire_binary.lxl`: a raw client binds every type in binary (the bytes PostgreSQL 19's `numeric_send`,
`uuid_send`, ... give), NULLs and text parameters, then reads the rows with every column binary (Describe portal
shows 1), with batches on and off, with the formats mixed, an INSERT ... RETURNING in binary, the same row in text
(a New York session: the timestamptz's text in it, its binary UTC), and a format code 2; run with `LEXDB_PG_PORT`
against PostgreSQL 19 the output is the same, byte for byte. `wire_cancel.lxl`: the key is `pg_backend_pid()`; a
long query cancelled with batches on and off and through the extended protocol, then the session goes on; a wrong
secret stops nothing (the query runs until the right one); a cancel while idle and another session's key do not
stop the next query. By hand: pgjdbc 42.7.14 with no URL options (a prepared INSERT and SELECT run 10 times with
BigDecimal, UUID, byte[], dates, times, timestamps, timestamptz, intervals, floats, arrays and NULLs; getters by
type after the threshold) gives the same output as against PostgreSQL 19; psql's Ctrl-C, JDBC `Statement.cancel()`
and `setQueryTimeout` stop a long query with 57014 as PostgreSQL 19 does.

### 9.139 Wrong answers and serious errors from the documentation pass (2026-11-24)

Ten entries of the documentation's KNOWN-ISSUES.md (lexdb built from main at 4fba817b) that gave a wrong answer, accepted
what a product refuses, or ran into its limit; each was checked against PostgreSQL 18, SQL Server 2022 and Oracle Free 23.26
and fixed where the product has the behaviour. Tests: `exec_wrong.lxl` (the statements of `wrong_queries.txt`, answers
PostgreSQL 18's, each with batches on and off), `tds_wrong.lxl` and `tds_raiserror.lxl` (lexdb-tds.md 18), `tns_wrong.lxl`
(lexdb-oracle.md 23).

1. **A numeric parameter divides as an integer** (`1 + p / 100`). Not the value (a parameter was coerced to its declared type
   all along) but its typing: `lexdb_bind.arithOid`, which `intChecked` uses to cast smallint and integer arithmetic to its
   type, typed a parameter inside an expression with no parameter types (text), so `p / 100` was read as `text / integer`,
   an integer, and `1 + p / 100` was cast to integer; it now takes the statement's and the outer values' types
   (`nestedOid`). And UPDATE, DELETE, INSERT and MERGE were planned with no parameter types at all
   (`newScopeIn(..., &[])`): they get the statement's (`ptypes` through `update`, `updateB`, `deleteB`, `insert`, `merge`,
   `batchDml`; an INSERT ... SELECT's scope too), which is what made a `LANGUAGE sql` procedure's `UPDATE ... SET salary =
   salary * (1 + p / 100)` change nothing. The T-SQL door's variables and parameters (`DECLARE @p decimal(5,2)`) are read
   as their declared type (`lexdb_tsql.runIn`: each `@p` of a decimal in the statement as `CAST(@p AS decimal(5,2))`), so
   `@p / 100` gets SQL Server's scale (`#tdiv`: 1.100000, not 20 digits) and `1 + @p / 100` is a decimal. Oracle's NUMBER
   variables and parameters were right (an Oracle `/` is `#ora_div`).
2. **Integer constant arithmetic did not overflow.** `intChecked` left arithmetic of constants alone unchecked (the Oracle door
   shares the binder and its literals are integers); it now checks it when a cast to smallint or integer is in it
   (`2147483647::int + 1`, `32767::smallint + 1::smallint`, `2147483647::int * 2`: 22003; T-SQL's `CAST(.. AS int) + 1`:
   8115), and not for literals alone: `SELECT 2147483647 + 1` still gives 2147483648 in the PostgreSQL door (PostgreSQL:
   22003; the binder cannot tell the Oracle door's NUMBER literals from the PostgreSQL door's integers without a dialect in
   `Names`, which the point path would pay for). PostgreSQL also folds the expression when it plans, so
   `select 2147483647::int + 1 from t where false` raises there and gives no rows here. The T-SQL door sends 8115's text
   (`Arithmetic overflow error converting expression to data type int.`) for the integer errors (`sqlMessage`).
3. **Enums** (`lexdb_enum.lxl`, new): comparisons (`< <= > >=`), MIN, MAX, GREATEST and LEAST of enum values, `=` and `<>`
   against a constant that is not a label (22P02) and the cast `'x'::mood` (`#enumchk`, 22P02) are made over the labels'
   places (`#enumpos`, `#enumat`) wherever they stand in a SELECT: select list, HAVING, GROUP BY, ORDER BY, window keys,
   CASE (`fix`, applied to the resolved lists of `planSelect`; WHERE and ON as before, through `fixIn`). A process that has
   seen no enum type does none of it (`lexdb_catalog.enumsOn`, set by CREATE TYPE, a table with an enum column decoded, an
   enum type read). Not done: MIN and MAX as window functions, ordered aggregates' ORDER BY keys
   (`array_agg(m ORDER BY m)`), a set operation's ORDER BY, arrays of enums, an enum's type name in `pg_typeof`.
4. **Mixed types** were not checked: CASE, COALESCE, GREATEST and LEAST (`unifyVals`), UNION, INTERSECT and EXCEPT
   (`planSet`) and VALUES (`valuesClash`) now give 42804 with PostgreSQL's text (`CASE types integer and boolean cannot be
   matched`, from `commonOid`'s category test: `lexdb_bind.clashOids`) for types of different categories among those every
   client knows (numbers, booleans, texts, dates and times, bytea, uuid: not a catalog's oid and name columns, whose typing
   is lexdb's own). An untyped text beside a number or a boolean is read as its type, 22P02 for one that is not (`1 = 'a'`,
   `1 + 'a'`, `x IN (1, 'a')`, `NULLIF(1, 'a')`, a CASE's or COALESCE's `'a'` beside an integer: `readLit`). Not done:
   `true AND 1`, `NOT 1` (42804), ARRAY[1, true], `1 IN (1, true)` (42883), and the Oracle door's ORA-00932 and ORA-01790 for
   the same mixes (it says ORA-01722 for a text that is not a number). Two tests had written the old answer down
   (`exec_bindtypes` U13, an int UNION text; `exec_held`'s column of mixed kinds: its counts of rows that gave way).
5. **The SQL standard's interval fields.** `INTERVAL '1' DAY` read `day` as a column alias and `'1-2' YEAR TO MONTH` was a
   syntax error: `typeName` and the typed literal read YEAR, MONTH, DAY, HOUR, MINUTE, SECOND or one TO a lower one, and
   SECOND(p) (`ivalFields`), kept in the interval type's `len` as `lexdb_time.IF_*` bits. A text is read in the fields'
   terms (`parseIvalFields`: a bare number in the lowest field's unit, `'1-2'`, `'03:04'` as minutes and seconds, `'1 2'`
   of DAY TO HOUR; `'1-14'` is 22015, `'1 2'` of YEAR TO MONTH 22007) and a value loses what is below its lowest field
   (`adjustFields`, PostgreSQL's AdjustIntervalForTypmod), in columns too (`interval day to second(3)`) and in casts. The
   text `'1 2:03:04'` (days and a time) reads as PostgreSQL's. Not read: `INTERVAL(3) '1' SECOND` (PostgreSQL: 42601). The
   Oracle door's own reading of its qualifiers is unchanged (`tns_wrong.lxl` keeps it).
6. to 8. are T-SQL's: lexdb-tds.md 18.
9. **DDL checks.** `DROP SEQUENCE s` while a column default calls `nextval('s')` is 2BP01 with PostgreSQL's DETAIL and HINT,
   and with CASCADE drops the defaults, each with its NOTICE (`seqDefaults`, over every table's defaults: a rare
   statement). A second PRIMARY KEY in CREATE TABLE is 42P16 (`P.multiPk`; the T-SQL door's 8110, the Oracle door's
   ORA-02260, which it already gave).
10. **A recursive CTE under LIMIT** stops once it has made the rows it must give. When the statement is a SELECT of the CTE
    alone (no WHERE, join, grouping, DISTINCT or ORDER BY) with a constant LIMIT (and OFFSET), the CTE's own limit is that
    many rows (`limitRecursion`) and `runRecursive` stops after the round that reaches them; max_recursion still ends one
    that does not get there. PostgreSQL also stops lazily for a WHERE, a join or an enclosing query block, which lexdb does
    not (54001 as before); the T-SQL door's TOP already did (SQL Server's stack spool), and Oracle's ORA-32044 for an
    endless one is Oracle's own.

**Measured** (base main bb025dc5, both built with -O, `LXL_HASH_SEED=1`, 20,000 statements, instructions per statement, two rounds
identical): prepared point select 33,100 / 33,100 (base / branch), INSERT 224,821 / 224,815, UPDATE by key 208,842 / 208,227; by
text (parsed and planned each time) select 119,455 / 118,811, INSERT 88,679 / 88,667, UPDATE 121,192 / 120,470. Over the wire
(`icount6.sh`, 20,000 point selects, two rounds each, alternated): 171,651 and 171,528 / 170,902 and 170,818 instructions,
96,579 and 96,599 / 95,874 and 96,137 cycles; L1 instruction-cache misses 284 and 281 / 338 and 347 per statement (the code's
layout: instructions and cycles are lower), branch misses 397 and 402 / 374 and 375. TPC-H SF1 (22 queries, base and branch
alternated twice, best of two): checksums equal on all 22, total 8,876 ms / 8,783 ms; q21 +1.9% in time with 6,852 / 6,856 million
instructions (code placement). An INSERT 22 to 58 instructions dearer than main's turned out to be the `clustered` string that
T-SQL's labels first added to `Table` (every table copy clones and drops it): the label lives in `Table.invalid` now (`CL_MARK`),
and a statement's parameter types are made once, with room for them (`scopeTypes`). The WHERE and ON of every statement no longer
clone each condition for the enum pass (`fixIn` returns it as it is when no enum type was seen), which is where select and
UPDATE got cheaper.


### 9.140 Robustness and wrong answers from the documentation pass (lexdb-robust.md)

An UPDATE's and DELETE's subqueries (SET, RETURNING) read the rows as the statement found them in every door (`updNew`: all the new rows first when the statement has
subqueries, then the writes; PostgreSQL 19, SQL Server 2022 and Oracle Free agree: `exec_robust`, `tds_robust`, `tns_robust`); MERGE has the same fault, fixed in 9.141. A LANGUAGE sql function's column is named as the function; `INTERVAL(p) '...' FIELD` and `INTERVAL FIELD '...'` are syntax errors and `INTERVAL(p)` keeps its
precision. Point selects: in process, 20,000 statements, `LXL_HASH_SEED=1`, base ca687450: select -31 instructions of 118,690, INSERT -5 of 4,120,225, UPDATE by key -22 of
4,146,084 (two rounds, equal).

### 9.141 The planned leftovers (lexdb-robust.md, "The leftovers")

MERGE's subqueries read the rows as the statement found them in all three doors (`mergePlan` / `mergeApply`); every Oracle login works in a schema of its name, made at its
first connection (lexdb-oracle.md section 22: `CREATE TABLE city` no longer meets the PostgreSQL door's `public.city`, `sa.t` is found); a package's public variables and
constants are read and assigned from PL/SQL outside the package, per session, with ORA-04068 for a call into a package another session made again (lexdb-oracle.md, "As built:
package variables"); a uniqueidentifier converts to and from binary again, OUTPUT takes no subquery (10705), a text column of VALUES has the session's collation, OBJECTPROPERTY's
TableHasNonclustIndex. Not done there, done in 9.143: PostgreSQL's bare-literal overflow, recursive CTEs under LIMIT. Point statements (base a15b9a64, in process by `pt2.lxl`, 20,000 statements, `LXL_HASH_SEED=1`, two rounds): select 122,345.01 instructions both, INSERT 55,062,708.50 against 55,062,708.51 and .52, UPDATE by key 55,081,434.34 and .35 against .34 and .41 (the first form of MERGE's dry insert, a check in `insertOne`, cost one instruction an INSERT and went to `conflictOf` and `upsertOld`); over the wire (`icount6.sh`, 3 passes, alternated twice) instructions 170,817 and 170,994 against 170,813 and 170,671, cycles 97,796 and 97,855 against 95,328 and 96,219.

### 9.142 QUALIFY and CHECK and foreign key constraints that are not enforced (lexdb-new-features.md 10.8)

Oracle 26ai's `QUALIFY cond` (commit 443310eb): a filter after the window step, before DISTINCT, ORDER BY and FETCH; select aliases visible; with no window call it is
the WHERE's (HAVING's) condition. `lexdb_parse.oraQualify` replaces the aliases and keeps a windowed one as a window named `#qualify` in `Stmt.windows`;
`WinPlan.qual` of the first window call carries it to the row engine's windowed loop (`qualifies`) and the pipeline's `winBody` (`winQual`, `PWin.qual`).
No field of `Stmt` or `Sel` was added: each would cost every statement a store.
The constraint states (commit fe8daf59): a CHECK or foreign key is *enforced* (new rows checked; `Table.invalid`'s `OFF_MARK` entries say it is not) and *valid* (the rows
there obey it: the name in `Table.invalid`, as NOT VALID's). A CHECK not enforced is held as `true OR expr`, so the write path's test of a row is untouched and a
table with none off pays nothing; a foreign key not enforced is kept out of `Table.fks` (an entry of `Table.invalid`, `FKOFF_MARK`), so the write path walks the keys as before; DDL, the catalogs and the error texts read the table joined (`joinFks`). The three
ALTER TABLE grammars make one alteration, `A_CON_STATE`, run by `conState` beside VALIDATE CONSTRAINT. PostgreSQL's NOT ENFORCED and ALTER CONSTRAINT [NOT]
ENFORCED (`exec_unenf`), T-SQL's WITH NOCHECK, NOCHECK CONSTRAINT, [WITH CHECK] CHECK CONSTRAINT (`tds_unenforced`), Oracle's DISABLE, ENABLE [NO]VALIDATE and
MODIFY CONSTRAINT (`tns_unenforced`); pg_constraint.conenforced (new in the table), is_disabled and is_not_trusted, STATUS and VALIDATED.

## As built: the bugs the user documentation found (KNOWN-ISSUES.md, 2026-11-24)

- **INSERT ... SELECT into a table with a foreign key and a CHECK that a row fails part way** gave 23505, not 23514. The rows of a chunk (`insertSelRows`,
  the foreign key's probe ahead) were still in `held` when the chunk's error came out of the row callback, and the flush after the query's end wrote them again
  (`c9_pkey`, `Key (id)=(1093)`). The chunk is taken out of `held` before it is written. UPDATE and MERGE of the same shape never held a chunk: they were right
  (`exec_docbugs`, `tds_docbugs`, `tns_docbugs`: 3,000 rows, batches off and on, 23514 / 547 / ORA-02290, 23503 / ORA-02291 for a parent missing at the end).
- **DROP COLUMN and CHECKs**: PostgreSQL drops every CHECK that reads the column (the check of several columns too), as lexdb did; SQL Server refuses for any check that
  reads it (5074 naming the check; its 4922 follows, the client's first error is 5074); Oracle drops a check that reads only that column and refuses one that reads
  others (ORA-12991). `lexdb_conerr.checkDropErr`.
- **A column constraint written `NOT VALID` with NOT ENFORCED** (before or after it) is 42601 at VALID, as PostgreSQL 18's; a table constraint takes both
  (`lexdb_parse.notValidSince`: the NOT VALID is looked for in the tokens the constraint read, outside brackets).

### 9.143 The second robustness slice (lexdb-robust.md, "The second slice")

A recursive CTE under LIMIT, TOP or FETCH FIRST with a WHERE, a join, a left join or a derived table over it stops when the query has its rows (`lexdb_recprobe`,
`probeRecursion`: the CTE made to a cap of rows, doubled until the query's levels keep enough; PostgreSQL 19 and SQL Server 2022 agree, Oracle's ORA-32044 is left), and a CTE read
twice is made whole again (`limitRecursion` had limited the other use too). `SELECT 2147483647 + 1` and the like in a select list are 22003 (`lexdb_litint`; the T-SQL door's 8115 and the
Oracle door's NUMBER are as before). An UPDATE of the SQL Server and Oracle doors tests only the checks that read a column it sets in every statement form (`laxRow`: the retry of the
statement is gone). Oracle package variables are INTO and OUT targets (`Cx.target`). T-SQL `FORMAT` has the dates of 46 cultures. Tests: `exec_robust2`, `tds_robust2`, `tns_robust2`.

### 9.144 NOT NULL constraints in PostgreSQL's catalogs, COPY's JSON, ON_ERROR and REJECT_LIMIT (lexdb-new-features.md 11)

`pg_constraint` has a row of contype `n` for each NOT NULL column (`lexdb_nncon`, `lexdb_nnalter`: the names given kept as marker entries in `Table.invalid`, the others
`table_column_not_null`; `CatSnap.nns`, read by the PostgreSQL door's catalogs only), `pg_get_constraintdef` reads `NOT NULL c`, ALTER TABLE ... DROP CONSTRAINT and RENAME CONSTRAINT act on
them. `COPY ... TO (FORMAT json [, FORCE_ARRAY])` writes one object a row (`lexdb_copyjson`); `COPY ... FROM` takes `ON_ERROR ignore` (a row a column's type does not take is skipped and
counted, a NOTICE at the end), `REJECT_LIMIT n` and `LOG_VERBOSITY verbose | silent` in the generic row loop only (the fast path takes no COPY with ON_ERROR). Tests `exec_nncon`, `exec_copyopts`.
Plan: Oracle annotations (lexdb-new-features.md 8.5).

## As built: a prepared DML statement run again over TNS, and the other doors' (2026-11-24)

ojdbc's second `executeUpdate()` of a PreparedStatement (an INSERT, UPDATE, DELETE, MERGE or block) was ORA-01008: the cursor is run again with an EXECUTE that has no SQL and no bind descriptions, the
values alone, which `lexdb_tns.readRequest` took for no values (lexdb-oracle.md, "a cursor run again"). pgjdbc 42.7.14 (`prepareThreshold` 0, 1 and 5, past the switch to a server-side statement) and
mssql-jdbc (sp_prepexec / sp_execute) re-execute INSERT, UPDATE, DELETE, SELECT and batches without a failure. Test `tns_reuse` (in process, with `tns.Execute.valuesOnly`), `OracleJdbc.reuse`
(256 passed against lexdb, 259 against Oracle Free). Point select, INSERT and UPDATE by key: equal within the placement noise of any change to the TNS door's file (lexdb-oracle.md).

### 9.145 The third bug slice (lexdb-robust.md, "The third bug slice")

COPY FROM STDIN refuses an option given twice (42601), FORCE_NOT_NULL / FORCE_NULL of no column (42703) or of one not copied (42P10) and HEADER 2 before its CopyInResponse, as PostgreSQL 18
does (`wire_copyerr`). The core's share of the slice's other doors: MIN and MAX keep the first of equal Val.Tsz instants (`lexdb_agg.takes`), an index-only scan does not read a Val.Tsz column
from its key (the instant alone, `lexdb_access.idCode`), MIN and MAX keep a time type's scale in OutCol.scale, an Oracle view's calls of stored functions are kept after its text
(`lexdb_sql.PLF_MARK`) and made lookups when it is read (`lexdb_routine.viewPlf`).

### 9.146 Assertions in the PostgreSQL and T-SQL doors; every write path checked (lexdb-new-features.md 14.1, 2026-11-25)

The SQL standard's CREATE ASSERTION / DROP ASSERTION / SET CONSTRAINTS in the PostgreSQL and T-SQL doors (Oracle's were built in section 14):
an assertion keeps the dialect it was made in and is checked for every door's writes, each door's error (23514, 547, ORA-08601), listed in
each door's catalog (information_schema.ASSERTIONS and CHECK_CONSTRAINTS; USER_/ALL_ASSERTIONS). The write paths audited (the table in 14.1):
UPDATE / DELETE / COPY with batch_rows are checked per batch (were refused), TRUNCATE and ALTER ... TYPE run the whole query, a foreign key's
ON UPDATE action is checked whatever the statement's SET, COPY's fast path is not taken for an asserted table (its rows could not be read back:
they went unchecked), Oracle's array DML is one check after its last run (as Oracle), and many rows put are checked by key 4,096 at a time
(a 1,000,000-row COPY into an asserted table 113 s -> 1.8 s). Tests pg_assert, tds_assert, tns_assert_doors; replica.py. lexdb_exec +8 lines.

### 9.147 The fourth bug slice (lexdb-robust.md, "The fourth bug slice")

The core's share of the slice: a foreign key between an integer and a numeric column (the Oracle door's; the PostgreSQL door still refuses numeric to bigint, `exec_bugs4`) compares values
(`lexdb_fkconv`: the parent found by its primary key's key made from the values, `pkKey`, which builds no row and made a foreign key's INSERT cheaper; the children by `fit`); a PL/SQL unit's
CREATE and DROP move the catalog's version (`lexdb_catalog.CAT_VERSION_KEY`), so plans kept over it are made again; SQL Server's reserved words (`lexdb_sql.tsqlReserved`) are refused as bare
names in the T-SQL door's parse.

### 9.148 The fifth bug slice (lexdb-robust.md, "The fifth bug slice")

The core's share of the slice: ALTER TABLE ... DROP COLUMN checks the views that read the table after the table's new definition is written, by planning their queries
(`lexdb_viewdep`): PostgreSQL's door refuses a column a view uses (2BP01; CASCADE drops those views), SQL Server's only for a schema-bound view (5074), Oracle's never; a view read with
fewer columns than it was made with is an error in every door. An assertion's check reads its tables with the assertion owner's rights (`Stmt.runAs`, as a view's query), and a
column's DDL on a table one reads marks it INVALID (Oracle's USER_ASSERTIONS). PostgreSQL's door is unchanged otherwise (`exec_bugs5`).

### 9.149 The sixth bug slice (lexdb-robust.md, "The sixth bug slice")

The core's share of the slice: DROP TABLE under views (`lexdb_viewdep.dropTable`): PostgreSQL's door refuses it with PostgreSQL's DETAIL and HINT and its CASCADE drops the views,
the SQL Server and Oracle doors drop the table (a view over it fails when read, and reads it again once one of the name is made). `information_schema.view_table_usage` and
`view_column_usage` exist (`lexdb_viewdep.usageRows`). The Oracle door's quoted names are exact (`lexdb_sql.oraQuoted`), with keys no fold reaches; the other doors' names are
unchanged (`exec_bugs6`).

### 9.150 The seventh bug slice (lexdb-robust.md, "The seventh bug slice")

The core's share: a `SELECT *` view keeps its columns as at its CREATE when its tables gain columns (`lexdb_viewdep.narrowed`: read through a derived table of its columns, by
position in the T-SQL door, by name in the others); an assertion's check of rows taken out of a table under NOT EXISTS is restricted to the outer rows of their join key's
values (`lexdb_assert.goneVals`, with `Store.beforeMark` and `Txn.changedKeys`: a key's value before a statement's mark). The PostgreSQL door: DROP TABLE's DETAIL names the
foreign keys on the table, `SET TRANSACTION READ ONLY` and `READ WRITE` take effect (`lexdb_txmode`), the same isolation level is taken after the first query;
`information_schema.domains` and `column_privileges` exist (`exec_bugs7`, `exec_bugs7d`).

### 9.151 The eighth bug slice (lexdb-robust.md, "The eighth bug slice")

The core's share: `Store.ro` (a replica's store, or a PostgreSQL session whose default is read-only) in `execStmt`, with `Txn.inBlock` telling a block from a statement alone;
`Session.roDefault` and `SET SESSION CHARACTERISTICS AS TRANSACTION READ ONLY | READ WRITE`, `SET default_transaction_read_only`; the package overloads (Oracle) in `lexdb_plsql` and
`lexdb_plcall`; T-SQL texts and DOMAINS (`exec_bugs8`, `tns_bugs8`, `tds_bugs8`).

## As built: skipping indexes for ILIKE and for OR (2026-11-26)

Two gaps in `lexdb_skip`'s pruning, found reviewing whether skipping indexes cover simple text search:

- **ILIKE.** `cSkipOf` (`lexdb_pipe`) took a LIKE only when it was simple and not folded, so PostgreSQL's `ILIKE` never
  reached an index. Now an ILIKE of literal text and `%` gives its pieces folded (`strings.toLowerAscii`, as
  `lexdb_lib.likeMatch` folds the pattern) with `SkipQuery.likeFold`. Against an index of the text as written:
  `ngrambf` probes each gram in each spelling (`bloomHasNgramsFold`: the gram's word with 0x20 cleared in a subset of
  its letters' bytes, at most 2^6 probes; a gram of more letters is taken as present); `tokenbf` checks only tokens
  without letters (`bloomHasTokens`'s `noLetters`); `set` matches its values folded (`lexdb_like.likePiecesFold`, no
  copy). `WITH (case_insensitive = true)` on `ngrambf` / `tokenbf` sets `SkipMeta.ci` (already persisted, until now set
  only for COLL_CI columns), so the summaries are folded and ILIKE is checked directly; LIKE still prunes on such an
  index, its pieces folded the same way. Other methods refuse the option (22023). ILIKE folds ASCII only, and so do
  both paths: a byte outside ASCII has no other spelling.
- **OR.** An OR prunes only as an IN list (equalities on one column) before. Now any other OR becomes a group in
  `SkipQuery.alts`: each alternative (the OR flattened) its own `SkipQuery` built by the same `cRangesOf` / `cSkipOf`,
  and no group when one alternative has nothing to check. `nodeExcludes` skips a node when every alternative of a group
  is excluded on it (`altsExclude`), and the cold path checks the persisted summaries the same way (`idxsExclude`, all of
  a page's summaries together, since alternatives may use different indexes). `hasAutoFilters` is unchanged: a table
  with no skipping index takes `scanLeaves` as before.

Tested by `exec_skip_like` (counts against the answer with no index; skipped-node counters; a cold restart) and the
OR and option cases added to `tds_skip_index` and `tns_skip_index`. Not done: patterns with `_` or an escape are still
not pruned (`likeSimple`), and `NOT LIKE` is not.

## As built: whole-word search for tokenbf (2026-11-26)

`tokenbf` could only prune a LIKE whose pattern put separators on both sides of a word (`'% timeout %'`): `'%timeout%'`
cannot be pruned soundly, since `%` may hold the rest of a longer word. Two ways to ask for a whole word now reach it:

- **`has_token(text, word)` and `has_token_ci`** (`lexdb_lib`; ClickHouse's `hasToken` / `hasTokenCaseInsensitive`
  names too), in every door (each binds through `lexdb_lib.entryOf`). Tokens are `tokenbf`'s exactly (`lexdb_token`:
  runs of ASCII letters and digits), so the index check is the function's own; a word that is not one token is 22023
  (and not pruned, so the rows give the error).
- **Constant regular expressions**: `~`, `~*` and `regexp_like` (SQL Server's and Oracle's flags too, read by
  `lexdb_lib.reSkipOf`, which also refuses a pattern that does not compile, global, and expanded).
  `lexdb_token.reRuns` reads the literal runs every match holds, conservatively (an alternation, `(?`, `***`, an
  unknown escape: nothing; a group or bracket skipped whole; a character before `* ? {` dropped), and per run whether a
  word boundary or anchor is next to it (`\y \m \M \b \A \Z ^ $`; RE2's `\b` is ASCII, so the character beyond is not
  a token byte). A run gives `tokenbf` its whole tokens (as a LIKE piece, `bloomHasTokens`) and `ngrambf` its n-grams.
- **Case.** A case-insensitive regular expression folds by Unicode's simple folding, under which `k` and `s` also match
  U+212A and U+017F, which split tokens: such a run is checked without the tokens (`TOK_NO_KS`) or n-grams (`noKS`)
  holding k or s. Against a filter of the text as written, n-grams are probed in each spelling and only tokens without
  letters are checked, as for ILIKE.
- **Where.** `cSkipBX` (`lexdb_pipe`) reads a compiled condition's bound tree (`BNode.Gen`), AND and OR in it too,
  since an OR with such a call compiles as one expression; LIKE and ILIKE calls inside it are read as `cSkipOf` reads
  `BNode.Like`. `SkipQuery.tokPl` / `tokRuns` / `tokFlags` carry the runs. `lexdb_token` is a new core module the
  library and the pipeline may import (`tests/lexdb/imports.py`).

Tested by `exec_skip_token` (the runs of 21 patterns; the functions; exact, case-insensitive and n-gram indexes;
OR; a pattern's error not hidden; a cold restart) and `has_token` / `REGEXP_LIKE` cases in `tds_skip_index` and
`tns_skip_index`.

## As built: large loads, 2 GiB I/O and bulk loads that commit (2026-11-30)

The user loaded a file larger than memory with lexmigrate and found two problems.

- **One read or write moves at most 2 GiB.** Linux's `pread` and `pwrite` move at most 0x7ffff000 bytes per call
  and return a short count for more. A log frame may be up to 4 GiB (`FRAME_MAX`, 9.127), and `lexdb_disk`'s
  `write`, `writePages` and `read` made one call for the whole length: a commit whose frame passed 2 GiB failed
  with "pwrite (short)", and a frame of 2 to 4 GiB read back at recovery would have had its tail as zeros, failed its
  CRC, and ended replay there. They now go in pieces of `IO_CHUNK` (64 MiB) through one aligned buffer of at most that
  size (`pwriteAll`; a short write goes on from where it stopped, a short read is the end of the file), so a large
  write no longer needs a second copy of itself in C memory either. Test `disk_chunks` (2.5 pieces each way, a read
  across a piece's edge and past the end of the file, on a real directory with O_DIRECT).
- **A bulk load was one transaction.** lexmigrate sent a table as one `INSERT BULK`, and a transaction's writes stay
  in memory (`Txn.writes`) until its commit: the server grew with the table (4,256 MB for 5 million rows of 200
  bytes, 1 GB of data, with `--cache-mb 256`), and the commit's frame was the whole table. lib/tds's `BulkOptions`
  has `batchRows` (not an INSERT BULK option); lib/sqlserver's `bulkStream` with `batchRows > 0` sends loads of
  that many rows, each its own INSERT BULK and message (`bulkLoads`), as bcp -b and SqlBulkCopy.BatchSize: outside a
  transaction each commits, and a failure ends that load only. lexmigrate's `--commit-rows N` (default 100,000; 0
  for one load per table) sets it for `migrate` and `restore`. The same restore peaks at 496 MB (10.4 s against 7.7
  s in one transaction; 1,700 MB and 9.6 s at 1,000,000 rows), and 30 million rows (6.6 GB of log) at about 730 MB
  during the load: the cache's budget with commits held at twice it (`commitLive`) and the allocator's share, flat
  over the load. Tests `tds_bulk_batches` (lexdb), the batch-rows case of `sqlserver_live_bulk_stream` (SQL Server
  2022, the same results), `tds_migrate` (direct at 250 rows a load, raw restore at 70, zstd in one).

Not changed: one transaction still holds all its writes in memory (no spill), and lexdb's TDS door holds a
SELECT's whole result before sending it (bounded by `max_statement_mem`, 256 MB by default), so lexmigrate cannot
dump a large table from lexdb itself; the PostgreSQL door streams (`runStreamed`).

## As built: compressed tables (2026-11-30)

### 9.152 Compressed tables

The user asked for compression for some tables (history tables), with an outside analysis
(`lexdb-history-compression.md`, not in the repo): a standalone segment format of 65,536-row groups, typed column
frames of 64 KiB and zstd level 3 took TPC-H SF1 `lineitem` to 131 MB, against 855 MB for the live table, and 141 MB
for Parquet v2 with zstd-3. Its baseline was a bug: a bulk load of 100,000 rows or more packed its leaves to a page of
rows, which the checkpoint encoded as column leaves 43% full (fixed in 6f69a00c, 9.112 "A bulk load into an empty
table"); the table is 346 MB.

**The choice, measured** on the 83,673 column leaves of the fixed table (Python with libzstd over the pages' bytes):
- zstd does nothing for lexdb's numbers, already frame-of-reference and bit packed (1.00x at 16 leaves a frame); what
  it compresses is text (`l_comment`, 171 of 326 MB of columns: 2.2x at one leaf a frame, 3.0x at sixteen) and each
  leaf's dictionaries and headers, which larger leaves share among more rows.
- One frame of a page's keys and columns is as small as frames of its text columns alone (212.5 against 211.5 MB), and
  much simpler: the bytes unpacked are a T_CLEAF page's, so every reader is unchanged.
- A leaf whose frame fits one 4 KiB page holds about 120 rows of `lineitem` (72 as a plain column leaf): about 200 MB,
  against about 170 MB for frames of sixteen leaves on several pages. One page per leaf keeps every part of the store
  as it is (a slot is a page: the free runs, forks' shared pages, read-ahead, followers, `countPages`), and a lookup
  reads one page. A zstd dictionary trained per column would take one-page leaves to about 178 MB (not built).
- LZ4 HC, which Lexell could decode in a par.map kernel, was 6% larger than zstd-3 (209 against 196.5 MB).

**The format.** Page type 8, `T_ZLEAF` (lexdb_page): `[16..18)` n, `[18..22)` K and `[22..26)` L (u32: what a
T_CLEAF page would give its keys, front coded, and its columns), `[26..28)` Z, `[28..28+Z)` one zstd frame (level 3,
`lexdb_zip`) of those K + L bytes. Read, it is the column leaf the T_CLEAF page would give (`decodeColParts`,
`colLeafParts`, `colPartsOk`: the T_CLEAF readers made to take the parts from any buffer). An older lexdb reports the
page as damaged (its type).

**Writing.** A table's compression is `Spec.zip` (lexdb_cols), given with its layouts (`setColSpec`):
- `lexdb_rows.colBodyRangeZ`: a leaf that fits a page of columns is a T_CLEAF as before (compressed, it would take the
  page all the same, and cost a read an unpack); a larger one (keys and columns up to `ZMAX`, 60,000 bytes) is kept
  when its frame fits `ZROOM` (4,068), and its compressed page body (`zipBody`: `\xff\xfe`, K, L, the frame) goes to
  the checkpoint's `PageOut` (`CutNode.zb`, `LeafEnc.zb`, `leafBody`'s `zb`), never into a node; else None, and refit
  cuts it, as a column leaf over a page is cut.
- Room: `leafRoom`, `roomOf`, `applyBulkLoad` and refit size a compressed table's leaves by its frame's room and a
  cap of 12 pages of rows (`ZCAP_LEAF`). `colSize` of a compressed table is its frame's size at any size, even for a
  leaf a page of columns holds: measured from the plain size, the ratio learned was the plain one, leaves were sized
  to a page of columns, and none was ever compressed (the first load gave 3.6 million of 6 million rows in plain
  leaves).
- Each leaf written compressed is compressed once, in its fit test, on the checkpoint's task (libzstd's own
  allocations: not in a kernel).

**Reading.** zstd is not a kernel's: libzstd allocates with libc's malloc, and par.map's pool threads are made by raw
clone, with no TLS (the compiler's kernel check refuses an extern not declared `pure`; one declared pure that
allocates crashes there, as a probe showed). `decodeChecked` (a kernel's) leaves a T_ZLEAF page as `zraw` (its bytes
from 16, one memcpy); `finishDecoded` unpacks it (`load`, `installOnly`, `checkDecode`), and `decodeChunks` unpacks
a read's run in up to four batches, each one `ZSTD_decompress` of its frames one after another (zstd takes a run of
frames) on a helper thread (`lexdb_zip.unpackBatch`, a `blocking` extern; lexdb sets `LXL_HELPERS` to 32), then
decodes the leaves across the cores (par.map). `intoNode` refuses a page not unpacked. A first version copied frames
byte by byte and unpacked one page at a time: the cold scan below took 839 ms; batches made it 668, memcpy 464, four
batches (sixteen kept the helpers spinning on the four cores) 437.

**SQL** (lexdb_catalog `ZIP_MARK`: the setting as its door names it, an entry of `Table.invalid` as `CL_MARK` is;
`zipOn` reads it; `pruneInvalid` keeps it, or any ALTER TABLE dropped it):
- PostgreSQL: `CREATE TABLE ... USING compressed | heap`, also in CREATE TABLE AS; `ALTER TABLE ... SET ACCESS METHOD
  { name | DEFAULT }` (the rows written again); 42704 for another method, 42809 for an index's. `pg_am` has
  `compressed` (oid 9152, type t); `pg_class.relam` names it.
- T-SQL: `WITH (DATA_COMPRESSION = NONE | ROW | PAGE [ON PARTITIONS (...)])` on the table or its clustered key (PAGE
  compresses; ROW is kept and shown); `ALTER TABLE ... REBUILD [PARTITION = ALL] [WITH (...)]`; COLUMNSTORE and
  COLUMNSTORE_ARCHIVE 10798, another word 102, `PARTITION = n` 7729, as SQL Server 2022 gives them. `sys.partitions`
  (new: tools/gen_sqlserver_syscat.py lists it; its two lines were added by hand, since a full run of the generator
  would have changed every date and GUID and dropped `trigger_events`, which is not in its list) shows it on the heap
  or clustered index.
- Oracle: `COMPRESS [BASIC | FOR OLTP]`, `ROW STORE COMPRESS [BASIC | ADVANCED]`, `NOCOMPRESS` on CREATE TABLE (and
  CREATE TABLE AS); `ALTER TABLE ... COMPRESS | NOCOMPRESS` (the leaves written from then on, as Oracle's new
  blocks), `ALTER TABLE ... MOVE [clause]` (the rows written again; alone, as it was); `COLUMN STORE COMPRESS`
  ORA-64307 as Oracle Database Free gives it. `USER_TABLES.COMPRESSION` and `COMPRESS_FOR`.
- Rows written again: `rewrite` with no changes, the new tree given its spec before the rows go in (`spec`), so the
  commit's bulk load sizes its leaves for it. Its rows are held as a type change's are (`max_statement_mem`).

**Measured** (lineitem SF1 loaded by one COPY, the server on CPUs 0-3, psql on 4-7; median of 5 cold scans, a
restart and the file evicted before each; 256 lookups by key):

| | Plain | Compressed |
|---|---:|---:|
| Data file after load and checkpoint | 346 MB | 207 MB |
| Leaves, rows each | 83,673, 71.7 | 50,004, 120.0 |
| COPY / its checkpoint | 5.5 / 2.8 s | 5.5 / 3.7 s |
| Scan of three decimals, cold / warm | 329 / 49 ms | 443 / 41 ms |
| Lookup p50, cold / warm | 0.242 / 0.018 ms | 0.208 / 0.018 ms |
| 20,000 random updates in one transaction / its checkpoint | 3.37 / 0.61 s | 3.36 / 1.18 s |
| Data file after the updates | 427 MB | 281 MB |

The analysis's segments remain 37% smaller (131 MB): they compress numbers too (byte-aligned, then zstd over 64 KiB),
and a frame is a column of 65,536 rows. lexdb's leaves keep 4 KiB pages, a lookup of 0.2 ms cold (the segments: 0.9
ms warm) and every write.

**Tests:** `exec_zip` (a compressed and a plain table, the same statements, 12 queries in both engines; a bulk load,
random inserts, updates of a long text, range deletes, between checkpoints; a snapshot across a checkpoint; SET
ACCESS METHOD both ways, kept through ADD, ALTER TYPE and DROP COLUMN; reopened after a crash; LEXDB_COLCHECK),
`tds_zip` (checked against SQL Server 2022: the same answers), `tns_zip` (checked against Oracle Database Free 23 by
hand, sqlplus in the container), replica.py with `t` and `r` compressed (the replica reads T_ZLEAF pages). User
documentation: docs/lexdb/compression.md, and each door's CREATE TABLE, ALTER TABLE and catalog pages.

Not done: secondary indexes are not compressed; compressing numbers; a partition's own setting (lexdb has no
partitions). The table's dictionary: 9.153.

### 9.153 Compressed tables' dictionaries (2026-11-30)

The user asked, after 9.152, whether text could compress better. Measured on three high-cardinality text columns
(TPC-H's `l_comment`, Bluesky post texts and record URIs, in 4 KiB blocks): zstd-3 2.96 / 1.60 / 2.89x; with a 64 KiB
dictionary trained per column 3.60 / 1.86 / 3.17x; LZ4 HC 2.17 / 1.19 / 1.81x; FSST (one table per column, a simple
build) 3.08 / 1.41 / 2.17x; order-0 entropy 1.87 / 1.47 / 1.62x. Compressing only the text columns, each in its own
frame, does not pay unless the text is unpacked only when read (keys and text frames unpacked at a read: 7.5 us a page
against 8.0 for the whole page; the text left packed: 2.4 us, the keys alone), which reaches every column reader; the
user chose a dictionary per table on the whole-page frame. On lineitem's pages: frames 15% smaller (16 KiB: 13%), trained
on the first tenth of the table only (500 samples, 0.15 s; 2,000, 0.6 s and 0.2% more), unpacked 7% faster; compressed
35% slower (34 against 25 us a page at level 3: level 1 with it is 25 us at 1.82x against 1.95x, kept at 3).

**Kept in the catalog tree** (lexdb_zip `DICT_KEY`, `TREE_KEY`): a dictionary as rows of 1 KiB pieces ("\x02zdict\x00"
+ its id + "\x00" + the piece's number and the count, four digits each; a 64 KiB value would be stored apart, and
the apply path sees only its stub), and "\x02ztree\x00" + the tree, its id. Logged, checkpointed and replicated as
any row. The id is zstd's (ZDICT_getDictID, from the content): a frame names it, so the page format is 9.152's and a
dictionary is the same in every process. The process's registry (lexdb_zip, `register`: a CDict and a DDict each)
takes a dictionary when all its pieces are applied (`piece`; `Db.zipRow` from `applyPut` of tree 1, `Fol.apply` on a
follower), when a store opens, before its log is replayed (`loadZipDicts`, after a count of the range: most stores
have none, and a scan would read ahead), and when a follower adopts a base, before a snapshot can read its pages
(`adopt`, `baseScan(-1, ...)` of the base not yet adopted: rows from before its checkpoint are in its pages only). A
tree's row gives its spec `zdict` (`giveDict`; a tree whose dictionary is not yet whole waits, `zipWaiting`).

**Safe with recovery:** a checkpoint compresses with its cut's copy of the specs (`CkCut.specs`); a spec has a
dictionary only once its rows are applied, so the checkpoint that writes pages with it has its rows in its tree 1:
recovery reads them before any page that names it. Dictionaries are never removed (pages of a dropped tree or of a
fork may name one).

**Trained** (`makeDict`: ZDICT_trainFromBuffer on a helper thread, at most 64 KiB and a tenth of the samples' bytes, at
least 32 samples):
- before a commit of 20,000 writes or more to a compressed table without one (`dictForLoad`, from `commit`): its rows,
  as leaves of about 12 KB of rows encoded by column (`lexdb_rows.colBodyAny`), at most 512; committed first, so the
  load's leaves are sized (the ratio is sampled again: `giveDict`) and compressed with it. COPY, INSERT ... SELECT, a
  bulk load's first batch, and the rewrites of 9.152 (`rewrite` gives the new tree its spec before the commit);
- after a checkpoint that brought a table's compressed leaves written without one to 64 (`wantDicts`), by a task of
  its own (`zipTrainer`, beside the writer and the checkpointer: a checkpoint cannot commit, a commit may wait for
  one): from its compressed leaves in memory. The leaves written before keep their frames until they change.

**Measured** (lineitem SF1, one COPY, as 9.152's table; the server on CPUs 0-3):

| | Plain | 9.152 | With its dictionary |
|---|---:|---:|---:|
| Data file | 346 MB | 207 MB | 175 MB |
| Rows a page | 72 | 120 | 141.5 |
| COPY / its checkpoint | 5.9 / 3.0 s | 5.5 / 3.7 s | 5.4 / 5.3 s |
| Scan of three decimals, cold / warm | 332 / 55 ms | 443 / 41 ms | 379 / 39 ms |
| Lookup p50, cold / warm | 0.248 / 0.018 ms | 0.208 / 0.018 ms | 0.204 / 0.018 ms |
| 20,000 random updates / their checkpoint | 3.49 / 0.60 s | 3.36 / 1.18 s | 3.40 / 1.45 s |

**A runtime bug found on the way** (e4644e9b): a par.map that began while a task was parked in a blocking C call left
the workers allocating from the main thread's heap, unlocked (the allocator's mode was keyed on every parked call,
rt_njobs, not on the maps, rt_npjobs): the trainer's ZDICT call on a helper during a parallel scan broke the heap.
Not a zstd matter: libzstd's malloc is libc's. (A first reading blamed the helpers' allocations; unpacking was
changed anyway to make each batch's context and output on the calling task, `lexdb_zip.newDCtx`, `Batch.out`.)

**Tests:** `exec_zipdict` (a table loaded by one statement of 30,000 rows: its dictionary made before the commit,
fewer pages than a table loaded in statements of 10,000, whose dictionary the trainer then makes; updates, deletes,
inserts; reopened after a crash with the registry emptied, `lexdb_zip.forgetAll`: the dictionaries read back at open),
replica.py (table `r` loaded with 25,000 rows: every compressed page names its dictionary; the replica, killed and
started again, reads them). User documentation: docs/lexdb/compression.md, "The table's dictionary".

### 9.154 CREATE INDEX in bounded memory (2026-11-30)

The user loaded a 17 GB database with lexmigrate and saw the server's memory climb while it built the indexes.
Measured on TPC-H lineitem (the server's cache 256 MB, each index built on a server just started): at SF1 (6M rows)
an index took +1.5 GB (a date), +2.2 GB (two integers), +2.5 GB (a text column) at its peak, and 1.0 to 2.0 GB of it
stayed resident for good; at SF5 (30M rows) +7.4 GB (the date) and +10.1 GB (the text). Two causes:

- **The build held the whole index about four times over.** `buildIndex` gathered every entry and every row's key as
  strings, sorted a permutation of them, copied them into the transaction's writes (`putRowLoad` cloned each key and
  value), and the commit built the whole log frame and every leaf in memory, dirty until a checkpoint: 250 to 400
  bytes of memory an entry, for entries of 30 to 50 bytes. One commit's records must also fit a frame (`FRAME_MAX`,
  4 GiB): an index of some 75M text entries would have failed with "transaction too large".
- **The runtime never gave the memory back** (fixed in compiler/native/rt.c): a chunk with no live block was retired
  with MADV_DONTNEED, and then the free-chunk list's link was written into it (`ch->qnext = hp_freelist`); with the
  kernel's huge pages "always" (this machine's), that one write faulted the whole 2 MiB back in. Retired chunks were
  all resident (1.1 GB of 2.3 GB after the text index); LXL_THP=0 showed it. The list is now kept apart (`hp_free`,
  4,096 chunks; past it a retired chunk is unmapped). Test lib/tests/run/heap_trim_returns.lxl (100 MB freed, then
  idle on a socket: returned after the fix, not before).

**The build now** (lexdb_ixbuild; lexdb_access `buildIndexStreamed`, from `addIndex`):

- **Sorted in at most `maintenance_work_mem`** (a session setting, PostgreSQL's name, units and range: 1MB to
  2147483647kB, 64MB by default; kept with the custom settings, so a block's ROLLBACK restores it). The entries are
  gathered by the three ways the build had (an integer column's words, plain columns by projection, any index row by
  row), each entry its key (the parts, then the row's key) and the length of the row's key at its end (the value is
  that suffix: no second string). When the sorter's buffer has taken the budget (a key's bytes and 64 an entry), the
  scan stops at the end of its leaf (a scan's callback holds the store: no file I/O there), the buffer is sorted
  (`sortOrder`, the radix sort the build had) and written as a run to a file `ixsort.<tree>` in the data directory
  (blocks of 64 KiB, each key front-coded against the one before; an entry never spans two: keys are 512 bytes at
  most), and the scan resumes after the last row key. The runs are merged with a heap, one block of each in memory.
  The file is removed at the end, and any left by a stop when a store opens.
- **Written in pieces before it is published** when it holds more than the budget, or 250,000 entries (`STREAM_MIN`),
  and the statement is the transaction's own (outside a block, the index's tree its only write so far): a commit of
  its own makes a tree with a marker row in the catalog tree ("\x02ixbuild\x00" + the tree), then the entries go into
  it in commits of a quarter of the budget's bytes (`pieceOf`: 1,000 to 100,000 entries); after each, when more than
  the cache's size is in memory, the build takes a checkpoint and evicts down to three quarters of the cache
  (`Store.relieveCache`; other commits wait only past twice the cache). The statement's transaction then takes back
  the creation of the index's first tree (`Txn.forgetCreate`), names the built one, and deletes the marker: its commit
  publishes the index. A unique index's duplicates are neighbours in the merge, as before; one found, or an error,
  drops the tree with its marker (`dropBuild`). A tree whose marker remains (a crash, a publish that failed) is dropped
  by `sweep`, at `bootstrap` and before each streamed build; trees being built in this process are noted in the memo.
  The tree is invisible to every query until the publish; its pieces are logged and replicated as any commit.
- **In a block, or for a rewrite's indexes** (`buildIndex`, the materialized views'; `buildWrite`'s `fillIndex`): the
  entries are still sorted in the budget, then written in the transaction as before (a unique duplicate takes them
  back, `undoTo`).
- **Each piece's leaves are packed whole** (`Db.applyBulkAppend`, beside `applyBulkLoad`, which needs an empty tree):
  a sorted run of puts whose keys all follow the tree's last, to a tree without a column layout, is packed into full
  leaves and each is hung at the right edge (`hang`, then `fixOverflow` up the edge), the edge's inner nodes marked
  dirty first, as `applyPut` marks its path (without that, a checkpoint never reached the new leaves: found by the
  cache growing to 5.7 GB at SF5). Entry-by-entry puts cost the first version a quarter of its time.

- **Sorted by the parts alone** (`sortOrderParts`): the entries of a buffer come in their rows' order (a scan's), so
  the radix sort reads only the bytes of each entry's parts past the common prefix (the low bits every value has as
  zero dropped), and equal parts stay in the rows' order (the sort is stable). An integer column's entries need some
  3 bytes, where the 8 bytes past the prefix ran into the row's key (62 bits, 6 passes): the date index's sort went
  from slower than the old build's to as fast.

**Measured** (lineitem, the server on CPUs 0-3, each index on a server just started; its memory's peak above where
it was before the build; the build's time, and the checkpoint's after it):

| Cache 256 MB | SF1 before | SF1 now | SF5 before | SF5 now |
|---|---:|---:|---:|---:|
| `l_shipdate` | +1.5 GB, 2.5 + 0.4 s | +0.39 GB, 4.7 s | +7.4 GB, 14.8 + 2.2 s | +0.35 GB, 22.7 s |
| `(l_partkey, l_suppkey)` | +2.2 GB, 4.1 + 0.5 s | +0.39 GB, 5.6 s | | +0.40 GB, 33.9 s |
| `l_comment` | +2.5 GB, 8.0 + 0.7 s | +0.41 GB, 8.8 s | +10.1 GB, 50.0 + 3.3 s | +0.47 GB, 50.9 s |
| `lower(l_comment)` | +2.3 GB, 21.3 + 0.7 s | +0.38 GB, 22.4 s | | +0.40 GB, 117 s |

| Cache 12.8 GB (the default here, a quarter of memory) | SF1 before | SF1 now | SF5 before | SF5 now |
|---|---:|---:|---:|---:|
| `l_shipdate` | +1.5 GB, 2.5 + 0.4 s | +1.1 GB, 2.8 + 0.5 s | +7.8 GB, 16.1 + 2.2 s | +4.3 GB, 14.3 + 1.9 s |
| `(l_partkey, l_suppkey)` | +2.3 GB, 4.0 + 0.5 s | +1.1 GB, 4.0 + 0.6 s | | |
| `l_comment` | | +1.2 GB, 6.7 + 0.8 s | +12.6 GB, 54.8 + 4.5 s | +5.1 GB, 39.7 + 2.9 s |

With a small cache the build takes its checkpoints as it goes (so "now" has none after) and stays near +0.4 GB at any
size; an integer column's index is then 25 to 35% slower than before at SF5. With a large one the new index's pages
stay in the cache, which is what holds the memory (bounded by the cache), and the build is as fast or faster. The
memory left resident after a build (some 300 MB over a 256 MB cache) is fragmentation: main-heap chunks holding a
few cached pages each.

**Tests:** `exec_ixbuild` (maintenance_work_mem 1MB: six indexes over 30,000 rows, each way of gathering, the first in
32 commits; queries against an unindexed copy; a unique duplicate leaves no tree and no marker; no run file left; in a
block, ROLLBACK and COMMIT; a build stopped by a crash, its tree dropped at the next bootstrap; the setting's SHOW,
RESET, units and range); `exec_analyze`'s SHOW ALL. By hand: a master and a replica, an index of 300,000 entries
built in pieces, the same answers on both. User documentation: docs/lexdb/bulk-load.md, "Building indexes on large
tables"; the PostgreSQL SET and SHOW pages.

### 9.155 Coarse-grained persistent skipping indexes (`minmax_multi`, `imprint`, `(diskPageNo, writeCkpt)`)

On a 100M-row / 12 GB compressed table (~3.1M 4 KiB `T_ZLEAF` leaves), summarizing every leaf individually in RAM
multiplies summary memory by ~250× relative to ClickHouse granules or PostgreSQL BRIN ranges (a single 2 KiB Bloom
filter per leaf would take ~6 GB of RAM), and `d6bf4cd8` disabled disk persistence after finding that `diskPageNo` alone
is reused across checkpoints (`exec_skip_reuse`) and that merging absent indexes into one shared array could treat a
missing/saturated index as empty.

- **Immutable `(diskPageNo, writeCkpt)` node identity (backwards-compatible):**
  - `T_INTERNAL` pages (`lexdb_page.nodeBodyE` / `bodyPage` / `decodeChecked`) store RLE-encoded varint per-child
    `writeCkpt` numbers after the child list whenever `b[13] = 1` (typically 3–5 bytes for a bulk-loaded internal node,
    zero fanout loss; legacy `b[13] = 0` pages still decode cleanly with `ckpt = 0`, which conservatively never matches
    persisted summaries).
  - `Meta` embeds up to `META_INLINE_MAX_TREES = 240` `(tree, rootWriteCkpt)` pairs directly in bytes `[128..4096)` of
    the `Meta` page (zero extra list pages), spilling to `Meta.rootCkpts` list pages only above 240 trees.
  - `Store.ensureTreeCkpts(tree)` runs on `CREATE SKIPPING INDEX` and `ANALYZE` (outside a transaction block) to
    checkpoint dirty roots or upgrade legacy `ckpt == 0` internal nodes without reading or recompressing clean data
    leaves.
- **Coarse granularity & bounded RAM (`lexdb_skip`):**
  - `SkipMeta` (v2 metadata; `decMeta` reads both v1 and v2) carries `granularity` (`WITH (granularity = N)` or
    `WITH (pages_per_range = N)`, `1..4096`; defaults: `64` for `minmax`/`minmax_multi`/`imprint`, `16` for
    `bloom_filter`, `4` for `set`/`ngrambf`/`tokenbf`).
  - Coarse indexes (`granularity > 1`) fold leaves into bounded parent-scoped staging accumulators during scans and
    `buildAndPersistIndex` instead of retaining per-leaf `IdxSum`s in RAM.
  - Non-saturated summaries persist in each index's companion B+tree `m.tree` keyed by 20-byte
    `(disk: u64 BE, ckpt: u64 BE, chunkIdx: u32 BE)` (`WHOLE_CHUNK = 0x7fffffff` for whole-node summaries; Bloom
    bitsets `>= 256 B` zstd-compressed via `lexdb_zip`), loaded lazily per queried index in `wantQuery` into per-index
    `DiskMap`s where every absent slot defaults to `saturatedIdxSum`.
  - `scanLeavesSkipMode` invokes `checkChunkSkipBar` inside internal nodes to jump across excluded `[ci .. ci + skip)`
    leaf chunks without loading their pages from disk (supporting both `AND` and mixed-granularity `OR`).
- **New compact methods:**
  - `minmax_multi` (`brin_multi`): up to `max_ranges` (`2..64`, default `16`) sorted disjoint `[lo, hi]` intervals per
    coarse range (int, date/time, text, JSON path), coalescing closest gaps (unsigned integer gap / longest common text
    prefix) so outliers do not defeat gap pruning.
  - `imprint`: 64-bit Column Imprint bitmask over `[minI, maxI]` (24 bytes/range, overflow-free `u64` binning and
    conservative monoidal re-binning on rollup) for integer/date/time columns.

**Tests:** `exec_skip_coarse` (first-query cold skipping verified with low `Store.stats().loads`, double-`UPDATE` page
reuse + `ANALYZE` refresh, `minmax_multi` int/text gap pruning with outliers, `imprint` gap pruning, mixed-granularity
`OR`, DML & MVCC `REPEATABLE READ` snapshot isolation, option errors), plus `exec_skip_index`, `exec_skip_json`,
`exec_skip_like`, `exec_skip_reuse`, `exec_skip_token`, `exec_rt_filter`, `exec_oldformats`, `page_codec`, `store_drop`.
User documentation: `LEXDB.md`, `docs/lexdb/skipping-indexes.md`, and the PostgreSQL / Oracle / SQL Server
`CREATE INDEX` reference pages.
