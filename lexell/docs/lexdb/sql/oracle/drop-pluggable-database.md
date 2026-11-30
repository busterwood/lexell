# DROP PLUGGABLE DATABASE

Drops a pluggable database and everything in it.

**Door:** Oracle (TNS). **Follows:** Oracle 23ai and 26ai.

## Syntax

```
DROP PLUGGABLE DATABASE pdb_name [ INCLUDING DATAFILES | KEEP DATAFILES ]
```

## Arguments

*pdb_name*
: The database (ORA-65011 when there is none). Not `freepdb1`, the default one, and not one in use (ORA-65025).

`INCLUDING DATAFILES`, `KEEP DATAFILES`
: Read and ignored: its pages go back to the free list either way.

## Differences from Oracle

- It need not be closed first.

## Examples

<!-- example: oracle -->
```sql
CREATE PLUGGABLE DATABASE scratch;
DROP PLUGGABLE DATABASE scratch INCLUDING DATAFILES;
DROP PLUGGABLE DATABASE scratch;
```

```text
Pluggable database created.

Pluggable database dropped.

ERROR:
ORA-65011: Pluggable database SCRATCH does not exist.
```

## See also

[CREATE PLUGGABLE DATABASE](create-pluggable-database.md)
