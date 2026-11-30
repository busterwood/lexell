# ALTER PLUGGABLE DATABASE

Opens or closes a pluggable database, or puts a fork back to its fork point.

**Door:** Oracle (TNS). **Follows:** Oracle 23ai and 26ai.

## Syntax

```
ALTER PLUGGABLE DATABASE pdb_name OPEN [ READ WRITE | READ ONLY ]
ALTER PLUGGABLE DATABASE pdb_name CLOSE [ IMMEDIATE ]
ALTER PLUGGABLE DATABASE pdb_name RESET [ FROM SOURCE ]      -- lexdb's
```

## Arguments

`OPEN`, `CLOSE`
: Whether new sessions may connect (a closed one is ORA-01109 at logon). Sessions already in it stay.

`RESET` [`FROM SOURCE`]
: lexdb's, for a fork (`CREATE PLUGGABLE DATABASE ... FROM`): back to its fork point, or to its source as it is now.
  Its sessions stay connected and see the reset database.

## Differences from Oracle

- `READ ONLY` opens it for writing too. `RESET` is lexdb's.

## Examples

<!-- example: oracle -->
```sql
CREATE PLUGGABLE DATABASE base;
ALTER SESSION SET CONTAINER = base;
CREATE TABLE t (v NUMBER);
INSERT INTO t VALUES (1);
COMMIT;
ALTER SESSION SET CONTAINER = freepdb1;
CREATE PLUGGABLE DATABASE work FROM base;
ALTER SESSION SET CONTAINER = work;
DELETE FROM t;
COMMIT;
ALTER SESSION SET CONTAINER = freepdb1;
ALTER PLUGGABLE DATABASE work RESET;
ALTER SESSION SET CONTAINER = work;
SELECT count(*) AS n FROM t;
ALTER SESSION SET CONTAINER = freepdb1;
```

```text
Pluggable database created.

Session altered.

Table created.

1 row created.

Commit complete.

Session altered.

Pluggable database created.

Session altered.

1 row deleted.

Commit complete.

Session altered.

Pluggable database altered.

Session altered.

N
-
1

1 row selected.

Session altered.
```

## See also

[CREATE PLUGGABLE DATABASE](create-pluggable-database.md), [DROP PLUGGABLE DATABASE](drop-pluggable-database.md)
