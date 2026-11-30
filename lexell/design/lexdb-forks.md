# lexdb: several databases, forks and fast test databases

Status: decided 2026-11-30 (section 8), being built in stages (section 7). This
note builds on [lexdb-multidb.md](lexdb-multidb.md), which is resumed for its
stages D1 to D7 and D9; its D8 is replaced by the fork.

## 1. The question

Two wants, taken together:

1. **Several databases in one server**, as SQL Server and PostgreSQL have them and
   as Oracle has PDBs.
2. **Very fast integration tests of application code against the database.** A
   test either works on a short-lived fork of the current database, or makes a
   new test database quickly and drops it afterwards.

What should the API be, and what can lexdb's storage do cheaply?

**Short answer.** Make the database the unit of isolation, and make a copy of a
database a *fork*. A fork shares the source's pages and writes its own, so making
one costs milliseconds whatever the data's size. Each door gets its own native
statement for it, and those statements already work in every testing tool:

- PostgreSQL: `CREATE DATABASE t TEMPLATE app`
- SQL Server: `CREATE DATABASE t AS COPY OF app`, and `AS SNAPSHOT OF` with
  `RESTORE ... FROM DATABASE_SNAPSHOT`
- Oracle: `CREATE PLUGGABLE DATABASE t FROM app SNAPSHOT COPY`

Three lexdb additions serve testing, and none of the other databases has them:

- **Temporary databases:** a fork that is dropped when the connection that made it
  closes.
- **`ALTER DATABASE t RESET`:** puts a fork back to its fork point while the
  application's connections stay open.
- **Forks of a database in use:** PostgreSQL refuses to copy a database while
  other sessions are connected to it; a lexdb fork reads one snapshot instead.

A whole-server fork (a reflink copy of the data directory, plus a second process,
section 5.1) was considered and not chosen: all of this is done inside one server.

## 2. What a test run needs

The application code under test opens its own connections, commits, runs its
migrations (DDL), and may use several connections and background jobs. That
rules out the cheapest trick:

- **Wrapping each test in a transaction that is rolled back.** Django's `TestCase`,
  Rails' transactional tests and Spring's `@Transactional` tests do this. It costs
  microseconds, but it breaks as soon as the code commits or uses a second
  connection.
- On Oracle (and MySQL), DDL commits on its own, so the trick fails there even
  for a single connection.

So isolation has to be at the database (or server) level. The requirements, most
important first:

| # | Requirement | Why |
|---|---|---|
| R1 | A fork or fresh copy in milliseconds, whatever the fixture's size | per-test isolation without a pool of databases prepared in advance |
| R2 | Committed work, many connections and DDL all behave as in production | the application is unchanged |
| R3 | Clean-up even when the test runner is killed | no stray databases piling up in CI |
| R4 | Many forks in parallel, from one fixture | parallel test workers |
| R5 | Reached with each dialect's own driver and connection string | .NET, Java and Python test suites need no lexdb client |
| R6 | Forking a database that is in use | fork "the current database" while the app or a developer is connected |
| R7 | Reset between tests without reconnecting | an application server started once per suite keeps its connection pool |

## 3. How others do it

| System | Mechanism | Cost | Limits |
|---|---|---|---|
| **PostgreSQL** | `CREATE DATABASE t TEMPLATE src` (`STRATEGY WAL_LOG`, the default since 15, or `FILE_COPY`). In 18, `file_copy_method = clone` makes `FILE_COPY` a copy-on-write file clone on XFS, Btrfs, ZFS or APFS | a copy is linear in size (about 67 s for 1 GB, against 0.2 s cloned, in one published test) | no other sessions may be connected to the source; `FILE_COPY` forces a checkpoint; no fork of a single table |
| **PG test tools** (pgtestdb, IntegreSQL) | template databases: migrate once, keyed by a hash of the migration files, then `CREATE DATABASE ... TEMPLATE` per test; IntegreSQL keeps a pool made ahead in the background | IntegreSQL reports about 250 ms average, 500 ms at most, for a tiny template | IntegreSQL is one more service to run; both work around the cost of the copy, not remove it |
| **SQL Server** | database snapshot: `CREATE DATABASE s ON (...) AS SNAPSHOT OF app` (sparse files, copy-on-first-write, **read-only**); `RESTORE DATABASE app FROM DATABASE_SNAPSHOT = 's'` reverts. A known NUnit pattern snapshots once and reverts after each test | the snapshot is fast; a revert is proportional to the pages changed | the revert needs exclusive access (callers set SINGLE_USER and kill sessions); one snapshot per revert; the snapshot is not a writable fork |
| **Azure SQL Database** | `CREATE DATABASE t AS COPY OF src` | asynchronous, minutes | a cloud service, not suited to tests |
| **Oracle** | PDB clones: `CREATE PLUGGABLE DATABASE t FROM src SNAPSHOT COPY` (a thin clone where the storage supports sparse files), a snapshot carousel, `FLASHBACK PLUGGABLE DATABASE ... TO RESTORE POINT` | thin clone: seconds | needs copy-on-write storage (Exadata/Exascale, ACFS, ZFS, or CLONEDB); otherwise a full copy |
| **MySQL** | a database is a schema; no clone statement (the Clone plugin copies a whole instance) | linear | n/a |
| **Neon** | branches: copy-on-write at the page server, at any LSN. "Reset from parent" restores the parent's latest state; CI orbs make a branch per run and delete it after | about 1 s through a REST API, plus starting the compute | a separate connection endpoint per branch; clean-up is the CI job's or a time-to-live's |
| **Dolt** | git for data: branches addressed in the connection string as `db/branch`; `DOLT_RESET('--hard')` | branch creation is O(1) | MySQL dialect only; a commit graph rather than plain databases |
| **Testcontainers** | a database container per suite | seconds per container | per suite, never per test; still needs one of the above per test |
| **Truncate or delete between tests** (Django `TransactionTestCase`, Respawn) | empty every table, reload the fixture | proportional to the fixture | slow with large fixtures; sequences and DDL drift |

What the strongest ones share:

- **Neon and Dolt:** a fork is copy-on-write and costs nothing up front.
- **The PG template tools:** the fixture is built once and keyed by a hash of the
  migrations.

Their weak points are where lexdb can do better:

- **PostgreSQL:** the source must have no other sessions.
- **SQL Server:** a revert needs exclusive access.
- **Neon:** clean-up is left to CI.
- **Everyone:** a reset ends the application's connections.

The user's message also named a "Canon Server". I couldn't place it; it may be a
dictation slip for one of the systems above.

## 4. What lexdb has today, measured

This is a native `-O` build of today's `cmd/lexdb.lxl`, with `--unsafe-no-sync`,
the server on CPUs 0 to 3 and psql as the client. The fixture is 40 tables, each
with a primary key and one secondary index, and 100,000 rows in all. The data
directory is on Btrfs.

| Step | Time |
|---|---:|
| start on an empty directory (bootstrap) | 62 ms |
| one trivial query (a psql process) | 5 ms |
| create 40 tables and 40 indexes | 9 ms |
| load 100,000 rows (`INSERT ... SELECT generate_series`) | 274 ms |
| truncate all 40 tables | 9 ms |
| stop (SIGTERM) | 34 ms |
| `cp -a --reflink=always` of the stopped data directory (68 MB, most of it the preallocated log) | 2.5 ms |
| start on the copy | 4.6 ms |

The storage facts that matter:

- **One store per data directory.** It holds `data.lxdb` and the log, and has a
  single catalog tree (`CATALOG = 1`). There is no notion of a database: every
  name connects to the same catalog (lexdb-multidb.md section 1).
- **The B+tree is copy-on-write on disk.**
  - A checkpoint writes a changed node to a new page and frees the old one.
  - In memory, each tree loads its own slots from disk pages. An inner page's
    children are page numbers, so two trees can point at the same page.
  - The log has `OP_CREATE` and `OP_DROP` for trees, but no clone.
- **Pages can already be kept from reuse.** A follower *hold* (9.73,
  `heldFree`) does it while a replica reads an older checkpoint. Snapshots keep
  old node versions in memory (`Hist`, `pinned`).
- **There is no in-memory server mode.** `lexdb_disk.sim` exists, but only for
  tests. `--unsafe-no-sync` already removes the fsync cost.

## 5. Ways to make a fork in lexdb

### 5.1 A whole-server fork (works today, almost)

The fork is a copy-on-write copy of the data directory with a second server
process on it. The copy above took 2.5 ms, and the server started on it in
4.6 ms. The copy must be consistent, so a running source has to pause:

1. take its writer and checkpointer lock;
2. run a checkpoint (or flush the log);
3. clone `data.lxdb` and the log files with FICLONE;
4. release the lock.

Writes pause for a few milliseconds. If the file system cannot clone, the copy
falls back to an ordinary one, which costs time proportional to the data.

- **For:** isolation in every respect, including caches, crashes and every door
  (PG, TDS, TNS) at once. Works with any dialect's connection string (a new
  port). Little code: a `lexdb fork SRC DST` command that asks the running server
  to pause over its control socket (as `repl.sock` does). Add `--port 0` (print
  the chosen port), `--ephemeral` (remove the directory on exit) and
  `--exit-with-parent` (R3).
- **Against:**
  - A process per fork, each with its own cache budget, so dozens in parallel is
    the practical limit.
  - The application is pointed at a port, not a database name.
  - No reset that keeps connections (R7).
  - It is not "several databases".

### 5.2 A logical copy (lexdb-multidb.md D8)

`CREATE DATABASE t TEMPLATE src` copies rows into new trees from one snapshot.
This is the parked design's D8. At today's load rate (about 365,000 rows/s
through INSERT ... SELECT; an in-engine copy should be faster), a 1-million-row
fixture costs roughly a second. That is better than PostgreSQL without clone,
but it fails R1 for large fixtures.

### 5.3 A copy-on-write database fork in one store (recommended)

Here the new database's trees share the source's pages on disk. Built on the
parked design's model B (one store, a catalog tree per database):

1. **The cut.** Fork from a checkpoint cut of the source's trees, so that every
   node it reaches is on disk. A source no one writes to, which is the usual
   fixture, has nothing to write; the cut already gives a consistent state while
   commits go on.
2. **Clone the trees.** For each of the source's table and index trees, make a
   new tree whose root is the same page. Log it as a new `OP_CLONE(tree,
   rootPage)`, so recovery and replicas see the same trees.
3. **Shared pages are counted.** Walk the source trees' inner pages (leaves are
   only named by their parents, about 1% of the pages) and add 1 to each page's
   count in a map of shared pages. The map is kept at checkpoints as list pages,
   as the free runs are, and recovery rebuilds it from `OP_CLONE` records after
   the last checkpoint. `freePage(p)` lowers p's count and frees the page only at
   zero. Pages never shared have no entry, so the code for every unshared page
   stays as fast as today.
4. **The catalog.** Write the fork's catalog rows with the new tree ids. This
   costs one row per object; D8's re-encoding does the same. Statistics are
   copied too: the data is identical.
5. **Writes** to the fork change only its own nodes. A checkpoint writes them to
   new pages and lowers the counts of the pages they replaced. The source
   behaves the same way.
6. **DROP** of the fork frees its own pages and lowers the counts of shared ones.
   Lexdb-multidb.md 5.9's chunked drop applies unchanged.

The cost of a fork is one cut, one walk of inner pages (cached in a test run),
one catalog commit and one small log record. That should be about a millisecond
for a test fixture, and still in milliseconds for gigabytes. This is an estimate
to confirm in the first stage, not a measurement.

The same mechanism serves:

- PostgreSQL's TEMPLATE;
- T-SQL's AS COPY OF;
- Oracle's SNAPSHOT COPY;
- RESET (drop the fork's trees and clone them again under the same database id,
  in one commit);
- a read-only snapshot database for T-SQL.

**Risk.** The free path, the checkpoint and recovery change. Shared counts must
survive a crash at any point between `OP_CLONE` and the next checkpoint, so
`crash.py` needs a fork-and-write client.

### 5.4 A fork in memory only

A fork could instead be a hold on a checkpoint (as a follower takes) with the
fork's changes kept only in memory. This is close to a writable replica. Nothing
changes on disk, and a crash loses the forks, which is fine for tests.

- **For:** it needs no change to the free path or to recovery.
- **Against:** a fork's writes cannot leave memory (fixtures loaded into a fork,
  or large test writes, need eviction for dirty nodes that never reach disk);
  while a fork lives, the source's checkpoints cannot reuse freed pages; and it
  serves only testing, not a real database copy.

**Recommendation: 5.3.** It is the same work as 5.4 in the places that matter
(trees, catalog, sessions), without 5.4's memory ceiling, and it gives
production a real clone.

## 6. Proposed API

### 6.1 Several databases

Take lexdb-multidb.md as designed: D1 (catalog routing), D2 (databases in the
engine), the doors D3 (PG), D4 (TDS) and D5 (TNS), and D6 (privileges). Its D8
(the logical template copy) is replaced by the fork (5.3).

### 6.2 Forks, in each door's own words

| Door | Statement | Meaning in lexdb |
|---|---|---|
| PG | `CREATE DATABASE t TEMPLATE src [STRATEGY ...]` | a fork of src at its latest commit; STRATEGY is read and ignored. Sessions in src do not block it (unlike PostgreSQL's 55006) |
| T-SQL | `CREATE DATABASE t AS COPY OF src` (Azure SQL syntax) | a fork, done when the statement returns |
| T-SQL | `CREATE DATABASE s ON (...) AS SNAPSHOT OF src` | a read-only fork (writes 3906, as SQL Server) |
| T-SQL | `RESTORE DATABASE src FROM DATABASE_SNAPSHOT = 's'` | src's trees become clones of s's. Other sessions are not thrown out: their next statement sees the restored data (6.4) |
| Oracle | `CREATE PLUGGABLE DATABASE t FROM src SNAPSHOT COPY` | a fork (with the parked design's D9) |

Each of these is a statement that existing testing tools already issue
(pgtestdb, IntegreSQL, Rails' and Django's PostgreSQL test-database creation
with a template, the SQL Server snapshot-and-revert NUnit pattern), and they
become instant on lexdb.

### 6.3 lexdb's additions, the same in every door

```sql
CREATE TEMPORARY DATABASE t TEMPLATE src;          -- PG form
CREATE TEMPORARY DATABASE t AS COPY OF src;        -- T-SQL form
ALTER DATABASE t RESET;                            -- back to its fork point
SELECT lexdb_fork('src');                          -- PG/T-SQL; FROM dual on Oracle
SELECT lexdb_fork('src', temporary => true);
```

- **`TEMPORARY`** ties the database to the connection that made it:
  - it is dropped (FORCE) when that connection closes, so clean-up survives a
    killed test runner (R3);
  - the next start's `bootstrap` drops temporary databases left by a crash;
  - other connections, including the application's, use it freely while it
    lives.
- **Commits to temporary databases skip the wait for the log flush.** A commit
  that writes only temporary databases does not wait for the flush, as with
  PostgreSQL's `synchronous_commit = off`. It is still logged, so recovery stays
  correct.
- **`RESET`** puts t back to its fork point: its trees become clones of the fork
  point's trees again, in one commit. This needs the fork point kept. Either:
  - (a) t keeps an implicit read-only snapshot database of its source as of the
    fork, which is cheap because it shares all its pages; or
  - (b) RESET forks the source again at the source's latest commit, which is
    Neon's "reset from parent".

  Recommendation: (a) by default, `RESET FROM SOURCE` for (b).
- **`lexdb_fork(src [, temporary])`** returns a new, unique name
  (`src_fork_<n>`). Parallel test workers then need no naming scheme (R4), and
  any driver can call it because it is a function call in every dialect.

### 6.4 Sessions across a reset or restore

The parked design already checks, at the start of each statement, whether the
session's database changed (5.8). A reset is a change of that kind:

- the session keeps its connection;
- its kept plans and descriptions go (the catalog version moves);
- an open transaction fails at commit with 40001.

This is what lets an application server started once per suite keep its pool
while the harness runs `ALTER DATABASE app_test RESET` between tests (R7).
Neither SQL Server's revert nor Neon's reset allows it.

### 6.5 The test flow this gives

Per suite:

```sql
CREATE DATABASE fixture;   -- then run migrations and seed it, once per hash of the migration files
```

Per test, with its own database:

```sql
SELECT lexdb_fork('fixture', temporary => true);   -- returns e.g. fixture_fork_17
-- the app connects with dbname=fixture_fork_17, runs, commits
-- the harness's connection closes, and the fork is dropped
```

Per test, with one database for the whole suite, the app's pool kept:

```sql
CREATE TEMPORARY DATABASE app_test TEMPLATE fixture;   -- once per suite
-- the app's pool connects to app_test, once
ALTER DATABASE app_test RESET;                          -- after each test
```

The expected cost per test is a few milliseconds for the fork or reset, still to
be measured, against today's 62 ms start plus the fixture's load. A small
Lexell test library (`lib/lexdbtest`) and a thin pytest fixture can wrap this,
but the statements are the API: any language's test framework can use them
through its usual driver.

## 7. Stages

Each stage keeps the lexdb suite passing (native, `LXL_NOCACHE=1`) and point
selects level (A/B instructions per statement). One agent at a time builds a
stage in its own worktree; the coordinator reviews, gates and merges it to main.

| Stage | Content | Status |
|---|---|---|
| F1 | D1: catalog routing, no behaviour change | merged 3b6d6ff0 |
| F2 | D2: databases in the engine, PG syntax | merged |
| F3 | D3: the PG door | merged |
| F4 | the store's clone (5.3) | merged |
| F5 | forks: TEMPLATE, TEMPORARY, RESET, lexdb_fork | merged |
| F6 | D4: the TDS door, AS COPY OF, snapshots (D7 cross-database reads not yet) | merged |
| F7 | D5 + D9: the TNS door, SNAPSHOT COPY | merged |
| F6b | D6: privileges | next |
| F8 | documentation | merged |


- **F1 to F3. The parked design's D1, D2 and D3**: databases in the engine and the
  PG door.
- **F4. The store's clone** (5.3):
  - `OP_CLONE`;
  - the shared-page counts, kept at checkpoints and rebuilt by recovery;
  - `freePage` lowering counts;
  - tests with the simulated store (fork, write to both sides, drop either side
    first, crash at each step, no page leaked or freed twice);
  - `crash.py` with a forking client;
  - the timing of a fork against fixture size.
- **F5.** PG `TEMPLATE` as a fork, `TEMPORARY`, `RESET`, `lexdb_fork`, and the
  skipped flush wait for temporary databases.
- **F6.** The TDS door (D4), with `AS COPY OF`, snapshots and the restore from a
  snapshot.
- **F7.** The TNS door (D5) and `SNAPSHOT COPY` (D9).
- **F8.** Documentation (docs/lexdb), and a page of test recipes for pytest, .NET,
  JUnit and Lexell.

## 8. Decisions (the user's, 2026-11-30)

1. **The multi-database design resumes**, with D8's logical copy replaced by the
   fork (5.3).
2. **No whole-server fork:** F0 is dropped; all of it is done inside the server.
3. **Shared pages on disk** (5.3).
4. **RESET:** to the fork point, and `RESET FROM SOURCE` for the source's latest
   state (6.3).
5. **The lexdb additions:** `TEMPORARY`, `RESET` and `lexdb_fork`, in all three
   dialects.

The user's options as first offered are in this file's history (b46254b6).

## 9. Sources

- PostgreSQL 18 `file_copy_method`: [postgresqlco.nf](https://postgresqlco.nf/doc/en/param/file_copy_method/),
  [commit message](https://postgresql.org/message-id/E1u25N2-003GyZ-1O%40gemulon.postgresql.org),
  [boringsql.com, instant database clones](https://boringsql.com/posts/instant-database-clones/)
- [pgtestdb](https://www.github.com/peterldowns/pgtestdb), [IntegreSQL](https://www.github.com/allaboutapps/integresql)
- SQL Server: [database snapshots](https://learn.microsoft.com/sql/relational-databases/databases/database-snapshots-sql-server),
  [reverting to a snapshot](https://learn.microsoft.com/sql/relational-databases/databases/revert-a-database-to-a-database-snapshot),
  [integration tests with snapshots](https://johnnyreilly.com/integration-tests-with-sql-server)
- Oracle: [cloning a PDB (23)](https://docs.oracle.com/en/database/oracle/oracle-database/23/multi/cloning-a-pdb.html),
  [the PDB snapshot carousel (21)](https://docs.oracle.com/en/database/oracle/oracle-database/21/multi/administering-pdb-snapshots.html)
- Neon: [branching](https://neon.com/docs/guides/branching), [reset from parent](https://neon.com/docs/guides/reset-from-parent),
  [CircleCI branches](https://neon.com/docs/guides/branching-circleci)
- Dolt: [using branches](https://docs.dolthub.com/sql-reference/version-control/branches),
  [connecting with branches](https://www.dolthub.com/blog/2023-04-28-connecting-to-a-database-with-branches)
- lexdb measurements (section 4): a `-O` build of `cmd/lexdb.lxl` started with
  `--unsafe-no-sync`, timed from Python with psql, under the bench lock.

## 10. As built

### F4: the store's clone (2026-11-30)

- **API.** `Store.cloneTree(txn, src)` gives a new tree's id. At the commit, an
  `OP_CLONE` record (key: the source's id) makes it a copy of src as of then.
  Its companion tree of large values comes with it. A commit whose source is
  gone fails with 40001.
- **On the master** (`applyClone`, `cloneSlot`).
  - **Making the clone.** The source's changed nodes are in memory (dirty nodes
    are never evicted), so they are copied. Its clean nodes are named by page,
    and each such page gains a reference. A clone of a checkpointed tree writes
    nothing: only its root page is shared. The column layouts are copied.
  - **Counting.** `Db.shared` holds the pages more than one tree reaches, as
    their references less one. A store with no clone has none, and its write
    paths pay one length test.
  - **A shared node changes** (`markDirty`, `unshare`). Its children gain a
    reference and its page loses one. Every write dirties its path from the
    root down, so a shared parent is always handled before its children.
  - **A shared node is let go** whole (`dropSubtree`, `releaseWhole`,
    `letGoShared`). Its page loses this tree's reference, and the slots below it
    forget their pages. This happens at the drop's commit, whether or not the
    node is loaded.
  - **A shared node merges** into another node of the tree (`releaseSlot`). It
    is treated as `unshare`.
  - **Dropped subtrees on disk.** The walk (`walkDropped`) stops at a shared
    page and takes one reference away, a decision taken under the lock page by
    page.
- **Persistence.**
  - The counts as of each checkpoint's cut are written as list pages, (page,
    references less one) pairs, named by the meta page at offset 112 (0 in
    older files). `sharedLog` holds the changes since, split at the cut as the
    freed pages are.
  - Recovery loads the counts, and replaying the log redoes the changes made
    after the cut.
  - `audit` walks a shared subtree once and checks that every count equals the
    references the trees make (`miscounted`).
- **A leak at close, found and fixed on the way.** It was there before this
  stage. A drop applied before a checkpoint's cut, whose slots a snapshot kept,
  had its pages released after that cut; a store stopped before the next
  checkpoint lost those pages for good. The checkpointer now takes one more
  checkpoint at close when such a release happened (`lateRelease`) or counts
  changed after the cut.
- **On a replica** (`Fol.cloneIn`, `aliasRoot`).
  - A base from before the clone names the source's root for it (later bases
    too, when the master wrote them before the clone).
  - Every epoch's changes to the source up to the clone's batch, range cuts
    included, are copied to the clone.
  - The master's next checkpoint names the clone's own root.
- **Tests.**
  - `store_clone`: clean and changed sources, clones of clones, changes and
    range deletes on both sides, drops in either order with the walk a page or
    two at a time, everything freed at the end, 16 random crashes. Each step is
    audited: nothing lost, freed twice or miscounted.
  - `follow_clone`: a replica equal to the master through clones, changes, a
    checkpoint, a tree its base has not, a dropped source and a snapshot kept
    across them.
  - Suite 451/451; `crash.py` 20 rounds; `replica.py` passed; TPC-H 22/22
    equal, total 0.986 of caf2050a.
- **Cost** (in-process instructions per statement, fixed hash seed, against
  caf2050a):

  | statement | change |
  |---|---:|
  | point select | 0 |
  | single-row INSERT, UPDATE | +80 (0.06%) |
  | block UPDATE | about +90 |

  The profile spreads it over functions this stage did not change: the
  compiler's inlining shifted as the store's write paths grew. The extra
  tests on a write's path are three comparisons.

### F5: forks in SQL (2026-11-30)

- **`CREATE DATABASE f TEMPLATE src`** (PostgreSQL's form; `postgres` names the
  default database) is a fork (`lexdb_dbs.fork`, `copyCatalog`). One commit:
  - every tree of src's tables and indexes, skipping indexes and materialized
    views' delta trees is cloned (`Store.cloneTree`);
  - the catalog rows of src's own are copied, with the clones' tree ids
    (`decTable`/`encTable`, `lexdb_skip` and `lexdb_mview` meta codecs);
  - the sequences get new ids and go on from the source's last value given
    (`seqNowOf`), as PostgreSQL's copy does;
  - the statistics come along.

  Sessions in src do not block it (PostgreSQL's 55006 is not copied). The
  caller must be a superuser or src's owner, unless src IS_TEMPLATE. Any
  database forks, the default one included.
- **The fork point.** A hidden database (state "h", named `\x01origin\x01` id)
  is made by the same commit. It is not listed and takes no connections, and it
  goes when the fork is dropped.
- **`ALTER DATABASE f RESET`** puts f back to its fork point, and **`RESET FROM
  SOURCE`** to its source as it is (which becomes the new fork point). Both are
  `lexdb_dbs.reset`: f's trees are dropped, its catalog's rows deleted, and the
  fork point's copied in. f keeps its catalog tree, so its sessions stay. Their
  kept plans are made again: the catalog version moves on and the store's
  catalog generation is bumped. Refused in a block (25001) and for a database
  that is not a fork (55000).
- **`CREATE TEMPORARY DATABASE`** (PG form) ties the database to the session.
  - The database's row has `temp` (that session's id), `origin` and `source`.
  - `Session.close` drops the session's temporaries. Sessions of others in them
    then end (57P01).
  - `lexdb_dbs.startup` drops whatever a crash or a stop left.
- **`SELECT lexdb_fork('src' [, temporary])`** returns the new database's name,
  `src_fork_N`. The parser makes it a CREATE DATABASE marked as a fork
  (`lexdb_parse.forkCall`), so it runs on the database statements' path; a
  check at execution time cost every prepared statement 17 to 32 instructions.
  It describes as one text column, for drivers' extended protocol, and takes
  parameters.
- **Not built.** Commits to a temporary database not waiting for the log
  flush: lexdb's snapshots read durable commits only, so a statement would not
  see the commit before it. A test server's `--unsafe-no-sync` already takes
  the flush's cost away.
- **Times** (psql over TCP, `--unsafe-no-sync`, a fixture of 40 tables with an
  index each and 100,000 rows that takes 278 ms to make):

  | step | time |
  |---|---:|
  | fork after a checkpoint | 0.7 ms |
  | fork of a just-loaded fixture | 2.5 ms |
  | RESET of a changed fork | 2.1 ms |
  | `lexdb_fork(..., true)` | 0.5 ms |
  | DROP of a fork | 3.6 ms |

- **Tests and gates.**
  - `exec_fork.lxl` covers fork, isolation, sequences, the view and the index,
    the statistics, a fork of the default database, RESET with its session kept
    and its plan made again, RESET FROM SOURCE, temporary databases, lexdb_fork
    (plain, temporary, prepared), DROP with its fork point, and a reopen dropping
    a leftover temporary database.
  - `multidb.py` has 32 steps. The TEMPLATE copy steps are recorded from
    PostgreSQL 18.6; the lexdb-only steps cover a fork of a database in use,
    RESET, RESET FROM SOURCE, a temporary database ended with its connection,
    and lexdb_fork.
  - Suite 452/452; TPC-H 22/22 equal, total 1.003.
  - Per statement against F4: prepared statements level; a text point select
    +24 (the parse-time check).

### F6: SQL Server's door (2026-11-30)

- **The login.** It attaches the session to LOGIN7's database (Initial
  Catalog; "" and master the default one); any refusal is 4060. The login's
  answer names the session's database (ENVCHANGE 1, INFO 5701).
- **USE.** master is the default database; tempdb, model and msdb are 916.
  Otherwise USE is `Session.useDatabase`: a missing database is 911, a refusal
  916. ENVCHANGE 1 carries the new name and the one before.
- **Statements.**
  - `CREATE DATABASE` with T-SQL's forms (file specs, CONTAINMENT, COLLATE and
    WITH options read; the collation kept).
  - `CREATE DATABASE x AS COPY OF [server.]src` (Azure SQL's form): a fork.
  - `CREATE DATABASE s ON (...) AS SNAPSHOT OF src`: a read-only fork.
    `Session.setDatabase` makes its sessions read-only (`roDefault` and the
    store handle's `ro`), so writes are 3906.
  - `RESTORE DATABASE src FROM DATABASE_SNAPSHOT = 's'`: src put back to the
    snapshot's state, as RESET does, its sessions kept (SQL Server makes them
    leave first). A snapshot of another database is 3141, a missing one 3201,
    one in a transaction 3021.
  - `ALTER DATABASE {name | CURRENT} MODIFY NAME = new`.
  - `DROP DATABASE [IF EXISTS] a [, b ...]`.
- **Errors.** `lexdb_tsqlerr.dbErr` maps the database statements' errors to
  SQL Server's numbers:
  - 1801 exists; 226 in a transaction;
  - 3701 drop missing; 3702 drop in use;
  - 5011 alter missing; 5030 rename refused; 262 permission.

  Messages that name a database name the session's.
- **sys.databases** lists every database: its id, collation, is_read_only, and
  a snapshot's source_database_id.
- **Names in another database.** `db.schema.name`, `db..name` and
  `server.db.schema.name` put a mark on the statement (`lexdb_sql.DB_MARK` in
  seqNames). The door checks it when the statement runs (`lexdb_tsql.dbNamed`):
  - the session's own database (or master in the default one) is read as
    before;
  - another existing one is 0A000 until cross-database reads (D7);
  - a missing one is 911.

  Before, the database part was dropped and the current database read.
- **Not built.** Cross-database reads (D7), and answers recorded from SQL
  Server 2022 for these statements (the numbers are the documented ones).
- **Gates.** `tds_multidb.lxl` (login, USE, tables per database, names in other
  databases, a login to a database and to a missing one, sys.databases, AS COPY
  OF, a snapshot and RESTORE, MODIFY NAME, the drops); `tds_ddlgaps`
  expectation updated (renaming the default database is lexdb's refusal); suite
  453/453; per statement level with F5 (prepared and text).

### F7: Oracle's door (2026-11-30)

- **Services are databases.** A connect descriptor's SERVICE_NAME or SID
  naming an existing database is that database. lexdb, freepdb1 and none are
  the default one; any other name is REFUSE 12514, as before. The session
  attaches at logon: ORA-01109 when the database is closed, ORA-00018 over its
  limit, ORA-01045 otherwise.
- **`ALTER SESSION SET CONTAINER = name`.** freepdb1, lexdb and cdb$root are
  the default database. It is refused in an open transaction (ORA-65023), and a
  missing database is ORA-65011. The session's schema becomes the user's own
  again.
- **SYS_CONTEXT('USERENV', ...)** CON_NAME and SERVICE_NAME are calls now
  (`#con_name`, `#con_id`): FREEPDB1 and 3 in the default database, else its
  name in capitals and its id - 2. CDB_NAME and DB_NAME stay LEXDB.
- **Statements** (D9).
  - `CREATE PLUGGABLE DATABASE x [...] [FROM src [@link] [SNAPSHOT COPY]]`: a
    fork when FROM names a source, else an empty database. The ADMIN USER
    clause, file name and storage clauses are read and set aside.
  - `DROP PLUGGABLE DATABASE x [INCLUDING | KEEP DATAFILES]`.
  - `ALTER PLUGGABLE DATABASE x OPEN [READ WRITE | READ ONLY] | CLOSE
    [IMMEDIATE]`, which allow connections or not.
  - Errors: ORA-65012 exists, ORA-65011 missing, ORA-65025 in use
    (`lexdb_oratext.oraOf`).
- **Not built.** V$PDBS (a view the catalog generator has not got) and
  V$CONTAINERS rows per database; ADMIN USER making a user.
- **Gates.** `tns_multidb.lxl` (CON_NAME/CON_ID, CREATE twice, a service per
  database and a missing one, SET CONTAINER there, back and to a missing one,
  SNAPSHOT COPY, CLOSE and OPEN, DROP); suite 454/454; per statement level with
  F6.

### F8: documentation (2026-11-30)

- **New pages.**
  - The guide, `docs/lexdb/databases.md`: databases per door, forks, RESET,
    temporary databases, recipes for pytest and xUnit, times, limits.
  - PostgreSQL: CREATE, ALTER and DROP DATABASE.
  - T-SQL: CREATE DATABASE, DROP DATABASE, RESTORE DATABASE.
  - Oracle: CREATE, ALTER and DROP PLUGGABLE DATABASE.
- **Updated pages.** USE, T-SQL's ALTER DATABASE (MODIFY NAME, RESET), Oracle's
  ALTER SESSION (SET CONTAINER), the connect pages, server options
  (`--strict-databases`), the overview, the catalog and session-function pages,
  KNOWN-ISSUES, the indexes, and a section in LEXDB.md.
- **RESET in all three dialects.** T-SQL's `ALTER DATABASE x RESET [FROM
  SOURCE]` and Oracle's `ALTER PLUGGABLE DATABASE x RESET [FROM SOURCE]`, as the
  design asked (tds_multidb, tns_multidb).
- **Checked.** Every new and changed page's examples pass (check_examples). Of
  the whole tree (1,720 examples), 15 differ, and they differ the same way with
  the build from before F1 (267057ff): older drift, not from this work. The
  docs tool now says "Pluggable database created." as SQL*Plus does.

