# Databases, forks and test databases

A lexdb server holds any number of databases, as a PostgreSQL or SQL Server instance does, and Oracle's pluggable
databases are the same thing seen through the Oracle door. Any database can be **forked**: a fork is a new
database that starts as an exact copy of its source and then changes on its own. A fork shares its source's pages
on disk until either side changes them, so making one takes about a millisecond, however large the source.

Forks make integration tests fast. Load a fixture database once, then give every test its own fork, or reset one
fork between tests.

## Databases

Every server starts with one database, `lexdb`. A store made before lexdb had databases opens with its data in
`lexdb`, and nothing is rewritten.

| | PostgreSQL door | SQL Server door | Oracle door |
|---|---|---|---|
| Make one | [CREATE DATABASE](sql/postgresql/create-database.md) | [CREATE DATABASE](sql/tsql/create-database.md) | [CREATE PLUGGABLE DATABASE](sql/oracle/create-pluggable-database.md) |
| Connect to one | `dbname=` in the connection string | `Database=` (Initial Catalog), or [USE](sql/tsql/use.md) | the service name, or [ALTER SESSION SET CONTAINER](sql/oracle/alter-session.md) |
| Rename, options | [ALTER DATABASE](sql/postgresql/alter-database.md) | [ALTER DATABASE](sql/tsql/alter-database.md) `MODIFY NAME` | [ALTER PLUGGABLE DATABASE](sql/oracle/alter-pluggable-database.md) `OPEN`/`CLOSE` |
| Drop one | [DROP DATABASE](sql/postgresql/drop-database.md) | [DROP DATABASE](sql/tsql/drop-database.md) | [DROP PLUGGABLE DATABASE](sql/oracle/drop-pluggable-database.md) |
| List them | `pg_database`, `psql -l` | `sys.databases` | `SYS_CONTEXT('USERENV', 'CON_NAME')` |

What each database has, and what the server shares:

- **Each database has its own** tables, views, indexes, schemas, sequences, types, functions and procedures,
  statistics, and grants on its objects.
- **The server shares** roles and logins, and the log, the cache and the data file. A transaction may change
  several databases and commits them together.
- **Temporary tables** are the session's whatever database it is in, as SQL Server's `tempdb` is.

The default database `lexdb` cannot be dropped or renamed. Its other names are `postgres` (PostgreSQL), `master`
(SQL Server), and `freepdb1` and the service `lexdb` (Oracle). A PostgreSQL client that names a database that does
not exist joins `lexdb`, so existing programs keep working. Start the server with `--strict-databases` to refuse
such a connection with FATAL 3D000, as PostgreSQL does (see [Server options](server-options.md)).

<!-- example: postgresql -->
```sql
CREATE DATABASE sales;
SELECT datname FROM pg_database WHERE datname IN ('lexdb', 'sales') ORDER BY datname;
\c sales
SELECT current_database();
CREATE TABLE orders (id int PRIMARY KEY, amount numeric(10, 2));
INSERT INTO orders VALUES (1, 9.50), (2, 120.00);
\c lexdb
SELECT count(*) FROM pg_tables WHERE tablename = 'orders';
```

```text
CREATE DATABASE
 datname
---------
 lexdb
 sales
(2 rows)

You are now connected to database "sales" as user "postgres".
 current_database
------------------
 sales
(1 row)

CREATE TABLE
INSERT 0 2
You are now connected to database "lexdb" as user "postgres".
 count
-------
     0
(1 row)
```

## Forks

A fork is made by naming a source database:

- PostgreSQL: `CREATE DATABASE f TEMPLATE source`;
- SQL Server: `CREATE DATABASE f AS COPY OF source`, or `AS SNAPSHOT OF source` for a read-only fork;
- Oracle: `CREATE PLUGGABLE DATABASE f FROM source SNAPSHOT COPY`;
- any door: `SELECT lexdb_fork('source')` (`FROM dual` in Oracle's), which makes a name for the fork and returns it.

The fork holds the source as it was when the fork's statement committed: its tables and their rows, indexes,
views, sequences (going on from the source's last value), statistics and grants. Sessions may be using the source
meanwhile; PostgreSQL refuses to copy a database while anyone else is connected to it, lexdb does not.

<!-- example: postgresql -->
```sql
CREATE DATABASE sales_test TEMPLATE sales;
\c sales_test
SELECT count(*), sum(amount) FROM orders;
DELETE FROM orders WHERE id = 1;
\c sales
SELECT count(*) FROM orders;
```

```text
CREATE DATABASE
You are now connected to database "sales_test" as user "postgres".
 count |  sum
-------+--------
     2 | 129.50
(1 row)

DELETE 1
You are now connected to database "sales" as user "postgres".
 count
-------
     2
(1 row)
```

Nothing is copied when a fork is made. The two databases share the source's pages, and a page is written apart the
first time either database changes it. So a fork costs a few milliseconds whatever the source's size. Its pages are
counted with the source's until they diverge, and `pg_database_size` counts every page a database reaches.

### Resetting a fork

`ALTER DATABASE f RESET` puts a fork back to its fork point, the state it was made with.
`ALTER DATABASE f RESET FROM SOURCE` puts it to its source's state now, which becomes its new fork point. Sessions
connected to the fork stay connected: their next statement sees the reset database, and statements they kept
prepared are planned again. A transaction a session had open in the fork fails at its commit.

<!-- example: postgresql -->
```sql
ALTER DATABASE sales_test RESET;
\c sales_test
SELECT count(*) FROM orders;
```

```text
ALTER DATABASE
You are now connected to database "sales_test" as user "postgres".
 count
-------
     2
(1 row)
```

SQL Server's `RESTORE DATABASE d FROM DATABASE_SNAPSHOT = 's'` puts a database back to a snapshot of it in the
same way (see [RESTORE DATABASE](sql/tsql/restore-database.md)).

### Temporary databases

`CREATE TEMPORARY DATABASE f TEMPLATE source` (PostgreSQL's form), `SELECT lexdb_fork('source', true)` in any door,
makes a database that is dropped when the session that made it ends. Other sessions may use it meanwhile; they end
with it (57P01). A crash or a stop leaves nothing behind: the next start drops the temporary databases of the
sessions before it. A test runner that is killed therefore leaves no test databases on the server.

<!-- example: postgresql -->
```sql
\c lexdb
SELECT lexdb_fork('sales', true);
```

```text
You are now connected to database "lexdb" as user "postgres".
  lexdb_fork
--------------
 sales_fork_9
(1 row)
```

## Integration tests

The fixture is built once per test run, by the application's migrations and seed data, in a database of its own.
Then there are two ways to give the tests a clean database.

**A fork per test.** Each test makes a temporary fork and points the application at it. The fork goes when the
connection that made it closes, even when the test runner dies.

```python
# pytest, psycopg 3: one database per test
import psycopg, pytest

ADMIN = "host=127.0.0.1 port=5432 user=postgres dbname=lexdb"

@pytest.fixture(scope="session")
def fixture_db():
    with psycopg.connect(ADMIN, autocommit=True) as c:
        c.execute("DROP DATABASE IF EXISTS app_fixture")
        c.execute("CREATE DATABASE app_fixture")
    run_migrations("host=127.0.0.1 port=5432 user=postgres dbname=app_fixture")   # the application's own
    return "app_fixture"

@pytest.fixture
def db(fixture_db):
    with psycopg.connect(ADMIN, autocommit=True) as owner:
        name = owner.execute("SELECT lexdb_fork(%s, true)", (fixture_db,)).fetchone()[0]
        yield f"host=127.0.0.1 port=5432 user=postgres dbname={name}"
    # the owner's connection closed: the fork is gone
```

**One database, reset between tests.** The application under test (a web server, say) starts once with its
connection pool pointed at one fork; after each test, the harness resets that fork. The pool keeps its
connections.

```csharp
// xUnit, Microsoft.Data.SqlClient: the application's connection string says Database=app_test
public sealed class Db : IAsyncLifetime {
    const string Admin = "Server=127.0.0.1,1433;User Id=sa;Password=x;Encrypt=false";
    static async Task Exec(string sql) {
        await using var c = new SqlConnection(Admin);
        await c.OpenAsync();
        await new SqlCommand(sql, c).ExecuteNonQueryAsync();
    }
    public Task InitializeAsync() => Exec("DROP DATABASE IF EXISTS app_test; CREATE DATABASE app_test AS COPY OF app_fixture");
    public Task ResetAsync() => Exec("ALTER DATABASE app_test RESET");      // after each test
    public Task DisposeAsync() => Exec("DROP DATABASE app_test");
}
```

`ALTER DATABASE ... RESET` is lexdb's, in every door (`ALTER PLUGGABLE DATABASE ... RESET` in Oracle's). SQL
Server's own way works too: make a snapshot after the fork
(`CREATE DATABASE app_test_start ON (NAME = n, FILENAME = 'f') AS SNAPSHOT OF app_test`) and put the database back
to it after each test (`RESTORE DATABASE app_test FROM DATABASE_SNAPSHOT = 'app_test_start'`).

Measured on one machine, through psql over TCP, with `--unsafe-no-sync`, for a fixture of 40 tables with an index
each and 100,000 rows (which takes 278 ms to load):

| Step | Time |
|---|---:|
| fork the fixture, after a checkpoint | 0.7 ms |
| fork the fixture just after loading it | 2.5 ms |
| `ALTER DATABASE ... RESET` of a changed fork | 2.1 ms |
| `SELECT lexdb_fork('fixture', true)` | 0.5 ms |
| `DROP DATABASE` of a fork | 3.6 ms |

For tests, start the server with `--unsafe-no-sync`, which takes the disk's flush out of every commit.

## Limits

- **Names in another database.** A statement reads and writes the session's database only:
  - PostgreSQL refuses a three-part name, as PostgreSQL does;
  - SQL Server's `other.dbo.t` is error 50000 when `other` exists, and 911 when it does not.

  Cross-database reads are planned.
- **Database privileges.** `CREATEDB`, `CONNECT`, `TEMPORARY` and `CREATE` on databases are not checked yet: any
  role may make a database. The owner (the role that made it, or `OWNER`) may alter and drop it, as a superuser may.
- **Collations and encodings.** Every database is UTF8; T-SQL's `COLLATE` on `CREATE DATABASE` is kept but not yet
  the default for new columns.
- **Oracle's catalog.** `V$PDBS` is not there, and `V$CONTAINERS` shows the default database.
