# ALTER DATABASE

Renames a database, changes its owner or options, sets the defaults its sessions start with, or puts a fork back to
its fork point.

**Door:** PostgreSQL. **Follows:** PostgreSQL 18.

## Syntax

```
ALTER DATABASE name RENAME TO new_name
ALTER DATABASE name OWNER TO { new_owner | CURRENT_USER | SESSION_USER }
ALTER DATABASE name [ WITH ] option [ ... ]
ALTER DATABASE name SET configuration_parameter { TO | = } { value | DEFAULT }
ALTER DATABASE name SET configuration_parameter FROM CURRENT
ALTER DATABASE name RESET configuration_parameter
ALTER DATABASE name RESET ALL
ALTER DATABASE name RESET [ FROM SOURCE ]

option:
    ALLOW_CONNECTIONS allowconn
  | CONNECTION LIMIT connlimit
  | IS_TEMPLATE istemplate
```

## Arguments

`RENAME TO`
: A new name. Not the default database `lexdb`, not the session's own database (0A000), and not while other
  sessions are in it (55006).

`OWNER TO`
: The new owner, a role that exists (42704).

`ALLOW_CONNECTIONS`, `CONNECTION LIMIT`, `IS_TEMPLATE`
: As in [CREATE DATABASE](create-database.md). Sessions already connected stay.

`SET`, `RESET` *parameter*
: The setting the database's sessions take when they connect (`SET timezone TO 'Europe/Paris'`); `RESET ALL`
  removes them all.

`RESET` (alone), `RESET FROM SOURCE`
: lexdb's, for a fork: `RESET` puts it back to its fork point (the state it was made with), `RESET FROM SOURCE` to its
  source's state now, which becomes its new fork point. Its sessions stay connected and see the reset database at
  their next statement; prepared statements are planned again; a transaction one had open fails at its commit. Not
  in a transaction block (25001); a database that is not a fork is 55000.

## Remarks

- Only the database's owner (or a member of its role) and superusers may alter it (42501).
- `ALTER DATABASE` (but `RESET` of a fork) may run in a transaction block.

## Differences from PostgreSQL

- `RESET` and `RESET FROM SOURCE` of a fork are lexdb's.
- `SET TABLESPACE` is not supported (0A000).

## Examples

### A. Settings for a database's sessions

<!-- example: postgresql -->
```sql
CREATE DATABASE paris;
ALTER DATABASE paris SET timezone TO 'Europe/Paris';
\c paris
SHOW timezone;
\c lexdb
```

```text
CREATE DATABASE
ALTER DATABASE
You are now connected to database "paris" as user "postgres".
   TimeZone
--------------
 Europe/Paris
(1 row)

You are now connected to database "lexdb" as user "postgres".
```

### B. A fork put back to its fork point

<!-- example: postgresql -->
```sql
CREATE DATABASE base;
\c base
CREATE TABLE t (v int);
INSERT INTO t VALUES (1), (2), (3);
\c lexdb
CREATE DATABASE work TEMPLATE base;
\c work
DELETE FROM t;
\c lexdb
ALTER DATABASE work RESET;
\c work
SELECT count(*) FROM t;
\c lexdb
```

```text
CREATE DATABASE
You are now connected to database "base" as user "postgres".
CREATE TABLE
INSERT 0 3
You are now connected to database "lexdb" as user "postgres".
CREATE DATABASE
You are now connected to database "work" as user "postgres".
DELETE 3
You are now connected to database "lexdb" as user "postgres".
ALTER DATABASE
You are now connected to database "work" as user "postgres".
 count
-------
     3
(1 row)

You are now connected to database "lexdb" as user "postgres".
```

## See also

[CREATE DATABASE](create-database.md), [DROP DATABASE](drop-database.md),
[Databases, forks and test databases](../../databases.md)
