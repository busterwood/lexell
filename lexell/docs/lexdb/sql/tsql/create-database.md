# CREATE DATABASE (Transact-SQL)

Makes a database: an empty one, a copy (a fork) of another, or a read-only snapshot of another.

**Door:** SQL Server (TDS). **Follows:** SQL Server 2022 and 2025, and Azure SQL Database's `AS COPY OF`.

## Syntax

```
CREATE DATABASE database_name
    [ CONTAINMENT = { NONE | PARTIAL } ]
    [ ON [ PRIMARY ] <filespec> [ ,...n ] [ LOG ON <filespec> [ ,...n ] ] ]
    [ COLLATE collation_name ]
    [ WITH <option> [ ,...n ] ]
[ ; ]

CREATE DATABASE database_name AS COPY OF [ server_name. ] source_database_name [ ; ]

CREATE DATABASE database_snapshot_name
    ON ( NAME = logical_file_name, FILENAME = 'os_file_name' ) [ ,...n ]
    AS SNAPSHOT OF source_database_name [ ; ]
```

## Arguments

*database_name*
: The new database's name. `master`, `tempdb`, `model`, `msdb` and `lexdb` are taken (1801).

`ON`, `LOG ON`, `CONTAINMENT`, `WITH` options
: Read and set aside: lexdb keeps every database in its one data file.

`COLLATE`
: Kept with the database (`sys.databases.collation_name`); not yet the default of new columns.

`AS COPY OF` *source*
: A fork of *source*: an exact copy as of the statement, made in milliseconds. The two share their pages until
  either changes them. Done when the statement returns (Azure SQL Database copies in the background).

`AS SNAPSHOT OF` *source*
: A read-only fork: writes in it are error 3906. [RESTORE DATABASE](restore-database.md) puts *source* back to it.

## Remarks

- Not in a transaction (226).
- Use the new database with [USE](use.md), or `Database=` (Initial Catalog) in the connection string.
- See [Databases, forks and test databases](../../databases.md).

## Differences from SQL Server

- `AS COPY OF` is Azure SQL Database's; SQL Server has no such statement. `AS SNAPSHOT OF` makes a snapshot without
  sparse files; sessions may stay in the source while it is made and restored.
- File specifications, sizes and growth are ignored.

## Examples

<!-- example: tsql -->
```sql
CREATE DATABASE sales;
USE sales;
CREATE TABLE orders (id int PRIMARY KEY, amount decimal(10, 2));
INSERT INTO orders VALUES (1, 9.50), (2, 120.00);
CREATE DATABASE sales_test AS COPY OF sales;
USE sales_test;
DELETE FROM orders WHERE id = 1;
SELECT count(*) AS n FROM orders;
USE sales;
SELECT count(*) AS n FROM orders;
USE lexdb;
CREATE DATABASE sales;
```

```text
Changed database context to 'sales'.
(2 rows affected)

Changed database context to 'sales_test'.
(1 row affected)

n
-
1

(1 row affected)

Changed database context to 'sales'.
n
-
2

(1 row affected)

Changed database context to 'lexdb'.
Msg 1801, Level 16, State 1, Line 12
Database 'sales' already exists. Choose a different database name.
```

## See also

[DROP DATABASE](drop-database.md), [RESTORE DATABASE](restore-database.md), [ALTER DATABASE](alter-database.md), [USE](use.md)
