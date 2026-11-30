# RESTORE DATABASE (Transact-SQL)

Puts a database back to a snapshot of it.

**Door:** SQL Server (TDS). **Follows:** SQL Server 2022 and 2025.

## Syntax

```
RESTORE DATABASE database_name FROM DATABASE_SNAPSHOT = database_snapshot_name [ ; ]
```

## Arguments

*database_name*
: The database to put back.

*database_snapshot_name*
: A snapshot of it, made with `CREATE DATABASE ... AS SNAPSHOT OF database_name`. Another database's snapshot is
  error 3141.

## Remarks

- The database's tables, rows and everything else become the snapshot's; the snapshot stays, so a test suite may
  restore after every test.
- Sessions in the database stay connected: their next statement sees the restored database, and statements they
  kept prepared are planned again. A transaction one had open fails.
- Not in a transaction (3021). Restores from backups are not supported.

## Differences from SQL Server

- SQL Server needs the database to itself (callers set `SINGLE_USER WITH ROLLBACK IMMEDIATE` first); lexdb does not.
- lexdb's `ALTER DATABASE name RESET` does the same for a fork, without a snapshot.

## Examples

<!-- example: tsql -->
```sql
CREATE DATABASE app;
USE app;
CREATE TABLE t (id int PRIMARY KEY);
INSERT INTO t VALUES (1), (2), (3);
USE lexdb;
CREATE DATABASE app_start ON (NAME = app_data, FILENAME = 'app_start.ss') AS SNAPSHOT OF app;
USE app;
DELETE FROM t;
USE lexdb;
RESTORE DATABASE app FROM DATABASE_SNAPSHOT = 'app_start';
USE app;
SELECT count(*) AS n FROM t;
USE lexdb;
```

```text
Changed database context to 'app'.
(3 rows affected)

Changed database context to 'lexdb'.
Changed database context to 'app'.
(3 rows affected)

Changed database context to 'lexdb'.
Changed database context to 'app'.
n
-
3

(1 row affected)

Changed database context to 'lexdb'.
```

## See also

[CREATE DATABASE](create-database.md), [ALTER DATABASE](alter-database.md)
