# DROP DATABASE (Transact-SQL)

Drops one or more databases.

**Door:** SQL Server (TDS). **Follows:** SQL Server 2022 and 2025.

## Syntax

```
DROP DATABASE [ IF EXISTS ] { database_name | database_snapshot_name } [ ,...n ] [ ; ]
```

## Arguments

`IF EXISTS`
: Names that are not databases are skipped.

*database_name*
: A database (3701 when there is none). Not `lexdb`, not the session's own database, and not one another session is
  using (3702).

## Remarks

- Not in a transaction (226).
- A fork's fork point, and a snapshot's place in its source, go with it.

## Examples

<!-- example: tsql -->
```sql
CREATE DATABASE a;
CREATE DATABASE b;
DROP DATABASE a, b;
DROP DATABASE IF EXISTS a;
DROP DATABASE a;
```

```text
Msg 3701, Level 11, State 1, Line 5
Cannot drop the database 'a', because it does not exist or you do not have permission.
```

## See also

[CREATE DATABASE](create-database.md)
