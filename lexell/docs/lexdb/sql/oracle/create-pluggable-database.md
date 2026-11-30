# CREATE PLUGGABLE DATABASE

Makes a pluggable database: an empty one, or a copy (a fork) of another.

**Door:** Oracle (TNS). **Follows:** Oracle 23ai and 26ai.

## Syntax

```
CREATE PLUGGABLE DATABASE pdb_name
    [ ADMIN USER admin_user_name IDENTIFIED BY password [ ROLES = ( role [, ...] ) ] ]
    [ FROM src_pdb_name [ @dblink ] [ SNAPSHOT COPY ] ]
    [ other_clause ... ]
```

## Arguments

*pdb_name*
: The new database's name. A service of that name connects to it.

`FROM` *src_pdb_name* [`SNAPSHOT COPY`]
: A fork of *src_pdb_name* (with or without `SNAPSHOT COPY`): an exact copy as of the statement, made in milliseconds,
  sharing its pages with the source until either changes them. `@dblink` names this server.

`ADMIN USER`, `FILE_NAME_CONVERT`, `STORAGE`, `PATH_PREFIX`, `CREATE_FILE_DEST` and the other clauses
: Read and set aside. Users are the server's, in every database.

## Remarks

- A lexdb pluggable database is a database of the server's ([Databases, forks and test databases](../../databases.md)):
  the PostgreSQL door's `CREATE DATABASE` makes the same thing.
- It is open when made. [ALTER PLUGGABLE DATABASE](alter-pluggable-database.md) closes and opens it, and puts a fork
  back to its fork point (`RESET`).
- Connect with its name as the service (`host:port/name`), or switch with
  [ALTER SESSION SET CONTAINER](alter-session.md).

## Differences from Oracle

- `SNAPSHOT COPY` needs no copy-on-write storage: every fork is thin.
- There is no root container (`CDB$ROOT`); any user may make a pluggable database, and the ADMIN USER is not made.

## Examples

<!-- example: oracle -->
```sql
CREATE PLUGGABLE DATABASE sales ADMIN USER padmin IDENTIFIED BY secret;
ALTER SESSION SET CONTAINER = sales;
SELECT SYS_CONTEXT('USERENV', 'CON_NAME') AS con FROM dual;
CREATE TABLE orders (id NUMBER PRIMARY KEY, amount NUMBER(10, 2));
INSERT INTO orders VALUES (1, 9.5);
COMMIT;
ALTER SESSION SET CONTAINER = freepdb1;
CREATE PLUGGABLE DATABASE sales_test FROM sales SNAPSHOT COPY;
ALTER SESSION SET CONTAINER = sales_test;
SELECT count(*) AS n FROM orders;
ALTER SESSION SET CONTAINER = freepdb1;
```

```text
Pluggable database created.

Session altered.

CON
-----
SALES

1 row selected.

Table created.

1 row created.

Commit complete.

Session altered.

Pluggable database created.

Session altered.

N
-
1

1 row selected.

Session altered.
```

## See also

[ALTER PLUGGABLE DATABASE](alter-pluggable-database.md), [DROP PLUGGABLE DATABASE](drop-pluggable-database.md),
[ALTER SESSION](alter-session.md)
