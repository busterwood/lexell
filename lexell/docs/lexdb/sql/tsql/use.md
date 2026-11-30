# USE (Transact-SQL)

Sets the session's database: one made with [CREATE DATABASE](create-database.md), or `lexdb`, the default database, which `master` names too.

**Door:** SQL Server (TDS). **Follows:** SQL Server 2022 and 2025.

## Syntax

```
USE { database_name | [database_name] }
[ ; ]
```

## Arguments

*database_name*
: A database. `master` is the default database `lexdb`.

## Remarks

- The client is told the new database and the one before (the same as SQL Server's `ENVCHANGE`), and message 5701
  says so. A login's `Database=` (Initial Catalog) is the session's first database.
- `USE` may be run in a transaction.
- SQL Server's other system databases (`tempdb`, `model`, `msdb`) are listed in `sys.databases` but cannot be
  opened: `USE` of one is error 916. A name that is not a database is error 911.
- A three-part name (`sales.dbo.emp`) in the session's database names its object; one in another database is error
  50000 (cross-database reads are not supported yet), and one in a database that is not there 911.

## Differences from SQL Server

- `master` is the default database `lexdb`, not a system database of its own.

## Examples

### A. Use the database

<!-- example: tsql -->
```sql
USE lexdb;
SELECT DB_NAME() AS db;
```

```text
Changed database context to 'lexdb'.
db
-----
lexdb

(1 row affected)
```

### B. master is lexdb

<!-- example: tsql -->
```sql
USE [master];
SELECT DB_NAME() AS db;
```

```text
Changed database context to 'lexdb'.
db
-----
lexdb

(1 row affected)
```

### C. Errors

<!-- example: tsql -->
```sql
USE tempdb;
USE nothere;
```

```text
Msg 916, Level 14, State 1, Line 1
The server principal "sa" is not able to access the database "tempdb" under the current security context.
Msg 911, Level 16, State 1, Line 2
Database 'nothere' does not exist. Make sure that the name is entered correctly.
```

## See also

[ALTER DATABASE](alter-database.md) · [EXECUTE](execute.md)
