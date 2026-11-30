# SET TRANSACTION

Sets properties of the next transaction.

**Door:** Oracle (TNS). **Follows:** Oracle AI Database 26ai (23.26) and 23ai.

## Syntax

```
SET TRANSACTION { READ ONLY | READ WRITE
                | ISOLATION LEVEL { SERIALIZABLE | READ COMMITTED }
                | NAME 'text' }
```

## Remarks

- `ISOLATION LEVEL READ COMMITTED` (the default) and `ISOLATION LEVEL SERIALIZABLE` set the level of the transaction
  the statement begins; the next one has the session's level again (`ALTER SESSION SET ISOLATION_LEVEL`). At
  `SERIALIZABLE`, `COMMIT` checks whether anything the transaction read has changed; if so it fails with ORA-08177 and
  the transaction should be run again. See [Transactions](../../transactions.md).
- `READ ONLY`, `READ WRITE` and `NAME` are accepted and change nothing: a transaction declared `READ ONLY` can still
  change data.
- Oracle requires `SET TRANSACTION` to be the first statement of a transaction; lexdb does not check.

## Differences from Oracle

- `READ ONLY` is not enforced (example B).
- lexdb's `SERIALIZABLE` is serializable: two transactions that each read both rows and change one of them (a write
  skew) cannot both commit, the second fails with ORA-08177. Oracle's is snapshot isolation and lets both commit.
- `USE ROLLBACK SEGMENT` is not supported.

## Examples

### A. The forms that are accepted

<!-- example: oracle -->
```sql
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SET TRANSACTION READ ONLY;
SET TRANSACTION READ WRITE;
SET TRANSACTION NAME 'x';
```

```text
Statement processed.

Statement processed.

Statement processed.

Statement processed.
```

### B. READ ONLY does not stop changes

<!-- example: oracle -->
```sql
CREATE TABLE tx (a NUMBER);
COMMIT;
SET TRANSACTION READ ONLY;
INSERT INTO tx VALUES (99);
COMMIT;
SELECT COUNT(*) AS rows_inserted FROM tx;
```

```text
Table created.

Commit complete.

Statement processed.

1 row created.

Commit complete.

ROWS_INSERTED
-------------
            1

1 row selected.
```

## See also

[COMMIT](commit.md), [ROLLBACK](rollback.md)
