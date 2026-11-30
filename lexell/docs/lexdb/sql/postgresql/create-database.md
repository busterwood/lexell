# CREATE DATABASE

Makes a database: an empty one, or a fork of an existing one.

**Door:** PostgreSQL. **Follows:** PostgreSQL 18.

## Syntax

```
CREATE [ TEMPORARY | TEMP ] DATABASE name
    [ [ WITH ] [ OWNER [=] user_name ]
           [ TEMPLATE [=] template ]
           [ ENCODING [=] encoding ]
           [ LOCALE [=] locale ] [ LC_COLLATE [=] lc_collate ] [ LC_CTYPE [=] lc_ctype ]
           [ ICU_LOCALE [=] icu_locale ] [ LOCALE_PROVIDER [=] provider ] [ COLLATION_VERSION [=] version ]
           [ TABLESPACE [=] pg_default ]
           [ ALLOW_CONNECTIONS [=] allowconn ]
           [ CONNECTION LIMIT [=] connlimit ]
           [ IS_TEMPLATE [=] istemplate ]
           [ STRATEGY [=] strategy ] ]

SELECT lexdb_fork ( 'source' [ , temporary ] )
```

## Arguments

*name*
: The new database's name, 1 to 63 bytes. `lexdb`, `postgres`, `template0`, `template1`, `master`, `tempdb`,
  `model`, `msdb` and `freepdb1` are taken (42P04).

`TEMPORARY`
: lexdb's: the database is dropped when the session that made it ends, and at the next start if the server stops
  first. Other sessions may use it meanwhile.

`OWNER`
: The role that owns the database (`CURRENT_USER` the session's). Without it, the session's role.

`TEMPLATE`
: `template0` or `template1` (or none): an empty database. Any other database: a **fork** of it (see Remarks).

`ENCODING`
: `UTF8` (or `UTF-8`, `UNICODE`, 6). Another encoding is 0A000.

`LOCALE`, `LC_COLLATE`, `LC_CTYPE`, `ICU_LOCALE`, `LOCALE_PROVIDER`, `COLLATION_VERSION`
: Read and ignored: lexdb's text comparisons are bytewise (`C`) in this door.

`TABLESPACE`
: `pg_default` only (42704 for another).

`ALLOW_CONNECTIONS`
: `false`: connections are refused (55000) until [ALTER DATABASE](alter-database.md) allows them.

`CONNECTION LIMIT`
: The most sessions in the database at once, -1 (the default) for no limit. Superusers are not counted against it
  (53300 over it).

`IS_TEMPLATE`
: Marks the database as a template: any role may fork it, and it cannot be dropped.

`STRATEGY`
: `wal_log` or `file_copy`: read and ignored (a fork copies nothing).

`lexdb_fork(` *source* `[,` *temporary* `])`
: lexdb's: a fork of *source*, named *source*`_fork_`*n*, and its name as the result. *temporary* `true` makes it
  `TEMPORARY`. It may be called with parameters (`SELECT lexdb_fork($1)`), and alone in its `SELECT`.

## Remarks

- **A fork** (`TEMPLATE` naming a database) holds the source as it was when the statement committed: tables and
  their rows, indexes, views, sequences (going on from the source's last value), types, functions, statistics and
  grants. Nothing is copied: the two databases share pages until either changes them, so a fork takes milliseconds
  whatever the source's size. See [Databases, forks and test databases](../../databases.md).
- Sessions may be connected to the source; PostgreSQL refuses (55006). The session must be a superuser or the
  source's owner, unless the source `IS_TEMPLATE`.
- A fork keeps its fork point: [ALTER DATABASE](alter-database.md) `RESET` puts it back.
- `CREATE DATABASE` cannot run in a transaction block (25001).
- Connect to the new database with its name in the connection string (`dbname=`), or `\c` in psql.

## Differences from PostgreSQL

- `TEMPORARY`, `RESET` and `lexdb_fork` are lexdb's.
- A copy from a template is a fork, made while the template is in use.
- `OID` is not supported (0A000); the locale options do nothing.
- `CREATEDB` is not checked yet: any role may make a database.

## Examples

### A. A database, and a fork of it

<!-- example: postgresql -->
```sql
CREATE DATABASE shop;
\c shop
CREATE TABLE item (id int PRIMARY KEY, name text);
INSERT INTO item VALUES (1, 'pen'), (2, 'ink');
\c lexdb
CREATE DATABASE shop_test TEMPLATE shop;
\c shop_test
DELETE FROM item WHERE id = 2;
SELECT * FROM item;
\c shop
SELECT count(*) FROM item;
\c lexdb
```

```text
CREATE DATABASE
You are now connected to database "shop" as user "postgres".
CREATE TABLE
INSERT 0 2
You are now connected to database "lexdb" as user "postgres".
CREATE DATABASE
You are now connected to database "shop_test" as user "postgres".
DELETE 1
 id | name
----+------
  1 | pen
(1 row)

You are now connected to database "shop" as user "postgres".
 count
-------
     2
(1 row)

You are now connected to database "lexdb" as user "postgres".
```

### B. Options

<!-- example: postgresql -->
```sql
CREATE DATABASE limited WITH OWNER = CURRENT_USER ENCODING 'UTF8' CONNECTION LIMIT 5;
SELECT datname, datconnlimit FROM pg_database WHERE datname = 'limited';
CREATE DATABASE latin ENCODING 'LATIN1';
```

```text
CREATE DATABASE
 datname | datconnlimit
---------+--------------
 limited |            5
(1 row)

ERROR:  lexdb: databases are UTF8; ENCODING LATIN1 is not supported
```

### C. A fork named for you

<!-- example: postgresql -->
```sql
SELECT lexdb_fork('shop');
```

```text
  lexdb_fork
--------------
 shop_fork_10
(1 row)
```

## See also

[ALTER DATABASE](alter-database.md), [DROP DATABASE](drop-database.md),
[Databases, forks and test databases](../../databases.md)
