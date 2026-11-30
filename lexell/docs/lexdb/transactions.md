# Transactions

How a transaction starts and ends in each door, what isolation lexdb gives, and what to do when a commit fails.

## Isolation

lexdb has two isolation levels: **read committed**, the default in every door (as in PostgreSQL, SQL Server and
Oracle), and **serializable**.

- **Read committed.** Each statement reads what was committed when it started. A transaction's own changes are seen
  by its later statements. Two transactions that change the same row run one after the other: the second waits for the
  first to commit or roll back, then reads the row again. A write skew is allowed: two transactions that each read
  both rows and change one of them both commit.
- **Constraints still hold at read committed.** A foreign key, a unique key, a `NOT NULL` or `CHECK` that
  `ALTER TABLE` adds, and a new foreign key are checked against what is committed. If another transaction commits a
  change that breaks a check the transaction already made (it deletes the parent row, takes the unique value, adds a
  `NULL`), the transaction's `COMMIT` fails with a serialization error. PostgreSQL and SQL Server make the other
  transaction wait instead.
- **Serializable.** At commit lexdb checks whether anything the transaction read has changed, phantoms included. If
  so the commit fails with a serialization error and the client runs the transaction again. lexdb's serializable is
  serializable in every door: Oracle's `SERIALIZABLE` and SQL Server's `SNAPSHOT` are snapshot isolation and allow a
  write skew, which lexdb fails.
- A **range delete** (a `DELETE` of a primary key range, which drops the range without reading its rows) takes no row
  locks. Its `COMMIT` fails with a serialization error when another transaction holds a row lock in the range, or
  committed a row into it after the `DELETE`.
- A transaction that only reads (`READ ONLY`, or a read replica's) sees a **snapshot**: the database as it was when
  it began. It never waits for writers, and writers never wait for it.
- Row locks (`SELECT ... FOR UPDATE`) avoid the retries in the common read-then-update case at serializable.

| | PostgreSQL | SQL Server | Oracle |
|---|---|---|---|
| Read committed | the default; `READ UNCOMMITTED` too | the default; `READ UNCOMMITTED` too | the default |
| Serializable | `SERIALIZABLE`, `REPEATABLE READ` | `SERIALIZABLE`, `REPEATABLE READ`, `SNAPSHOT` | `SERIALIZABLE` |
| For one transaction | `BEGIN ISOLATION LEVEL ...`, `SET TRANSACTION ISOLATION LEVEL ...` before its first statement | (none: the level is the session's) | `SET TRANSACTION ISOLATION LEVEL ...`, first in the transaction |
| For the session | `SET default_transaction_isolation`, `SET SESSION CHARACTERISTICS AS TRANSACTION ISOLATION LEVEL ...`, the connection's options | `SET TRANSACTION ISOLATION LEVEL ...`; a driver's `BeginTransaction(level)` | `ALTER SESSION SET ISOLATION_LEVEL = READ_COMMITTED \| SERIALIZABLE` |
| Shown by | `SHOW transaction_isolation` | `sys.dm_exec_sessions.transaction_isolation_level` (1 to 5, the level named) | |

- lexdb's read committed is SQL Server's with `READ_COMMITTED_SNAPSHOT ON` (Azure SQL's default): a reader does not
  wait for a writer and never reads uncommitted rows, whatever `READ UNCOMMITTED` or `ALTER DATABASE` says.
- In the Oracle door a serializable session's transaction begins at its first query, so that its reads are checked;
  a read committed one begins at the first `INSERT`, `UPDATE`, `DELETE`, `MERGE` or `SELECT ... FOR UPDATE`, as
  Oracle's.
- In the PostgreSQL door `READ ONLY` is enforced (a write gives 25006); in the Oracle door `SET TRANSACTION READ ONLY`
  is accepted and does not stop writes.

| Door | The serialization failure |
|---|---|
| PostgreSQL | SQLSTATE `40001` |
| SQL Server | error 1205 |
| Oracle | `ORA-08177` |

A program that writes should be ready to run its transaction again after one of these, at either level.

## Starting and ending a transaction

| | PostgreSQL | SQL Server | Oracle |
|---|---|---|---|
| Begin | `BEGIN` or `START TRANSACTION`; otherwise each statement is its own transaction | `BEGIN TRANSACTION`; otherwise each statement is its own transaction (`SET IMPLICIT_TRANSACTIONS ON` begins one at the first statement) | the first `INSERT`, `UPDATE`, `DELETE`, `MERGE` or `SELECT ... FOR UPDATE`, or `SET TRANSACTION`; in a serializable session also the first query |
| End | `COMMIT`, `ROLLBACK` | `COMMIT`, `ROLLBACK` | `COMMIT`, `ROLLBACK` |
| Savepoints | `SAVEPOINT`, `ROLLBACK TO` | `SAVE TRANSACTION`, `ROLLBACK TRANSACTION name` | `SAVEPOINT`, `ROLLBACK TO` |
| Reference pages | [BEGIN](sql/postgresql/begin.md), [COMMIT](sql/postgresql/commit.md) | [BEGIN TRANSACTION](sql/tsql/begin-transaction.md), [COMMIT](sql/tsql/commit-transaction.md) | [COMMIT](sql/oracle/commit.md), [ROLLBACK](sql/oracle/rollback.md), [SAVEPOINT](sql/oracle/savepoint.md) |

- A client in **autocommit** mode (a JDBC connection by default) commits after every statement. Turn it off
  (`setAutoCommit(false)`) before using savepoints or an Oracle `ROLLBACK`.
- A **failed statement** is undone by itself; the transaction and the statements before it stay, in every door.
  The exceptions are noted on the pages: in PostgreSQL an error inside a transaction block puts the transaction in
  the aborted state until `ROLLBACK`, and T-SQL's `SET XACT_ABORT ON` rolls back the whole transaction on an error.
- **DDL.** In the PostgreSQL and SQL Server doors most DDL (`CREATE TABLE`, `ALTER TABLE`, ...) is part of the
  transaction and rolls back with it. In the Oracle door DDL commits the open transaction first, as in Oracle.
- **Sequences.** In the PostgreSQL door `nextval` is not rolled back: a value taken in a transaction that rolls back
  is not given again.

## Assertions at the end of a statement and of a transaction

An [assertion](assertions.md) is checked after each statement that writes a table it reads. A deferrable one may wait
for the commit (`INITIALLY DEFERRED`, or `SET CONSTRAINTS`, `SET CONSTRAINT` in Oracle): a violation then fails the
`COMMIT` (23514; 547 naming `COMMIT TRANSACTION`, with `@@TRANCOUNT` 0 afterwards; ORA-02091 over ORA-08601) and the
transaction is rolled back. A statement's violation undoes the statement and keeps the transaction (PostgreSQL:
aborts it, as after any error; SQL Server with `XACT_ABORT ON`: rolls it back). Two transactions that add rows which
only together break an assertion cannot both succeed: the second waits for the first, then fails or passes.

## Transactions and replicas

A read replica serves read-only snapshots; a write on a replica is refused (PostgreSQL `25006`, SQL Server 3906, Oracle
`ORA-16000`). Use `WAIT FOR LSN` to read your own writes: see [replicas](replicas.md).

## See also

[Overview](overview.md), [SET TRANSACTION (Oracle)](sql/oracle/set-transaction.md),
[SET TRANSACTION ISOLATION LEVEL (T-SQL)](sql/tsql/set-transaction-isolation-level.md),
[SET XACT_ABORT](sql/tsql/set-xact-abort.md), [Errors (T-SQL)](sql/tsql/errors.md), [Errors (Oracle)](sql/oracle/errors.md)
