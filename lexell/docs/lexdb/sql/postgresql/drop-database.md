# DROP DATABASE

Drops a database, its tables and everything else in it.

**Door:** PostgreSQL. **Follows:** PostgreSQL 18.

## Syntax

```
DROP DATABASE [ IF EXISTS ] name [ [ WITH ] ( FORCE ) ]
```

## Arguments

`IF EXISTS`
: A database that is not there gives a notice, not an error (3D000).

*name*
: The database. Not `lexdb` (0A000), not the session's own (55006), not a template (42809).

`FORCE`
: Drops it although other sessions are in it: each ends at its next statement (FATAL 57P01, the connection
  closed). Without it, other sessions in it are 55006, with a detail of how many.

## Remarks

- Only the owner and superusers may drop a database (42501).
- Not in a transaction block (25001).
- A fork's fork point goes with it. Its pages go back to the free list in the next checkpoints, those it shared with
  its source excepted.

## Differences from PostgreSQL

- With `FORCE`, the other sessions end at their next statement, not at once.

## Examples

<!-- example: postgresql -->
```sql
CREATE DATABASE scratch;
DROP DATABASE scratch;
DROP DATABASE IF EXISTS scratch;
DROP DATABASE lexdb;
```

```text
CREATE DATABASE
DROP DATABASE
NOTICE:  database "scratch" does not exist, skipping
DROP DATABASE
ERROR:  lexdb: the default database cannot be dropped or renamed
```

## See also

[CREATE DATABASE](create-database.md), [ALTER DATABASE](alter-database.md)
