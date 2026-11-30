# SET TRANSACTION ISOLATION LEVEL (Transact-SQL)

Sets the isolation level of the session's transactions.

**Door:** SQL Server (TDS). **Follows:** SQL Server 2022 and 2025.

## Syntax

```
SET TRANSACTION ISOLATION LEVEL
    { READ UNCOMMITTED
    | READ COMMITTED
    | REPEATABLE READ
    | SNAPSHOT
    | SERIALIZABLE
    }
[ ; ]
```

## Arguments

`READ COMMITTED`
: The default. Each statement reads what was committed when it started; two transactions that change the same row run
  one after the other.

`READ UNCOMMITTED`
: Runs as `READ COMMITTED`: lexdb never reads uncommitted rows.

`SERIALIZABLE`
: At `COMMIT` lexdb checks whether anything the transaction read has changed; if so the commit fails with error 1205
  and the transaction should be run again.

`REPEATABLE READ`, `SNAPSHOT`
: Run as `SERIALIZABLE`.

## Remarks

- The level is the session's: it holds for its later transactions until another `SET TRANSACTION ISOLATION LEVEL`,
  and a `ROLLBACK` does not undo it. `sys.dm_exec_sessions.transaction_isolation_level` shows the level named (1 to 5).
- A driver's `BeginTransaction(level)` (ADO.NET's, and others that send the level with their begin-transaction
  request) sets the session's level the same way.
- Set in a transaction, the level holds for the open transaction too when it has not read or written anything yet;
  else from the next one.
- At `READ COMMITTED` a reader does not wait for a writer, as SQL Server's with the database's
  `READ_COMMITTED_SNAPSHOT ON`. A check a statement made against other rows (a foreign key's parent, a unique value)
  that another transaction's commit then breaks fails the `COMMIT` with 1205, where SQL Server makes that transaction
  wait. See [Transactions](../../transactions.md).
- Drivers and tools send `SET TRANSACTION ISOLATION LEVEL READ COMMITTED` when they connect.

## Differences from SQL Server

- `READ COMMITTED` is snapshot-based whatever the database's `READ_COMMITTED_SNAPSHOT` says, and `READ UNCOMMITTED`
  does not read uncommitted rows.
- `SNAPSHOT` does not check the database's `ALLOW_SNAPSHOT_ISOLATION` (SQL Server: 3952), and it is serializable: a
  write skew fails with 1205 (SQL Server's lets both transactions commit). `SERIALIZABLE` and `REPEATABLE READ` take no
  locks: where SQL Server would make a transaction wait or choose a deadlock victim, lexdb fails a `COMMIT` with 1205.
- Set after the open transaction has run a statement, the new level waits for the next transaction (SQL Server changes
  it at once, but for a change to or from `SNAPSHOT`, 3951).
- `DBCC USEROPTIONS` is not available (102).

## Examples

### A. Set the level

<!-- example: tsql -->
```sql
SELECT transaction_isolation_level FROM sys.dm_exec_sessions WHERE session_id = @@SPID;
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
SELECT transaction_isolation_level FROM sys.dm_exec_sessions WHERE session_id = @@SPID;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
```

```text
transaction_isolation_level
---------------------------
2

(1 row affected)

transaction_isolation_level
---------------------------
4

(1 row affected)
```

### B. A level lexdb does not know

<!-- example: tsql -->
```sql
SET TRANSACTION ISOLATION LEVEL CHAOS;
```

```text
Msg 102, Level 15, State 1, Line 1
Incorrect syntax near 'CHAOS'.
```

## See also

[BEGIN TRANSACTION](begin-transaction.md) · [SET statements](set-statements.md) · [Transactions](../../transactions.md)
