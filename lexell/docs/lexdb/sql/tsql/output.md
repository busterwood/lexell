# OUTPUT clause (Transact-SQL)

Returns the rows an `INSERT`, `UPDATE`, `DELETE` or `MERGE` changed, as they were and as they are, either to the
client as a result set or into a table.

**Door:** SQL Server (TDS). **Follows:** SQL Server 2022 and 2025.

## Syntax

```
OUTPUT dml_select_list
| OUTPUT dml_select_list INTO { @table_variable | table_name | #temp_table } [ ( column_list ) ]
    [ OUTPUT dml_select_list ]

dml_select_list ::=
{ column_name | scalar_expression } [ [ AS ] column_alias ] [ ,...n ]

column_name ::=
{ DELETED | INSERTED | from_table_name } . { * | column_name }
| $action
```

## Arguments

`INSERTED.`*column*, `INSERTED.*`
: The row as the statement left it: the new row of an `INSERT`, the row after an `UPDATE`. Identity values,
  defaults and computed columns are filled in.

`DELETED.`*column*, `DELETED.*`
: The row as it was before an `UPDATE`, a `DELETE` or a `MERGE`. In a `MERGE`, a row it inserted has NULLs here,
  and a row it deleted has NULLs in `INSERTED`.

*from_table_name*`.`*column*
: A column of another table the statement reads: the source of a `MERGE`, or a table of an `UPDATE`'s or a
  `DELETE`'s `FROM`.

`$action`
: In `MERGE` only: `INSERT`, `UPDATE` or `DELETE`.

*scalar_expression*
: Any expression of these columns, constants and functions (`INSERTED.qty - DELETED.qty`).

`INTO` *target* [ `(` *column_list* `)` ]
: Inserts the rows into a table variable, a `#temp` table or a table instead of returning them. The target must
  exist (error 208, or 1087 for an undeclared table variable). Without *column_list*, the values go to the target's
  columns in order.

`INTO` ... `OUTPUT` *dml_select_list*
: A second list after `INTO`: its rows go to the client as well, as a result set (example F). The two lists are
  independent; each can name any column of `INSERTED`, `DELETED` and the other tables.

## Remarks

- With `INTO`, the statement returns no result set; its `(n rows affected)` counts the rows it changed. The statement
  and the insert of its output are one: if the insert fails, the statement is undone too.
- In an `INSERT`, the rows are those of the `VALUES`, the query or the `EXEC`; `DELETED` belongs to `UPDATE`,
  `DELETE` and `MERGE`.
- `OUTPUT` is the way to get the identity values of many inserted rows, where `SCOPE_IDENTITY()` gives only the last.
- The order of the output rows is not defined.
- `OUTPUT` takes no subquery, in any of the four statements: it is error 10705, as in SQL Server. Read the other
  table in a join or the `MERGE` source, and use `INSERTED` and `DELETED` for the changed row.
- The target's own name or alias is not in scope (error 4104): write `INSERTED.id`, not `t.id`. Nor is `DELETED` in
  an `INSERT` (4104), `$action` outside `MERGE` (207), or the source of a `MERGE` whose only clauses are `WHEN NOT
  MATCHED BY SOURCE` (4104).
- A table with an enabled trigger for what the statement does (an `AFTER` or `INSTEAD OF` trigger on `UPDATE` for an
  `UPDATE`, and so on) takes no `OUTPUT` that returns rows to the client: error 334. `OUTPUT ... INTO` alone is
  allowed there.

## Nested in INSERT ... SELECT

An `INSERT ... SELECT` can read the rows of an `INSERT`, `UPDATE`, `DELETE` or `MERGE` with `OUTPUT`, written in
parentheses in its `FROM` as a derived table (example G):

```
INSERT [ INTO ] target [ ( column_list ) ]
SELECT select_list FROM ( dml_statement_with_OUTPUT ) [ AS ] alias [ ( column_alias [ ,...n ] ) ]
[ WHERE search_condition ]
```

The nested statement runs first and in full; the `SELECT` filters and shapes its output rows, and the `INSERT` adds
them. The two are one statement: if either fails, both are undone. SQL Server's rules hold, with its error numbers:

- The nested statement must have an `OUTPUT` list that returns rows: 10716 without one, 10720 with `OUTPUT ... INTO`
  before it. Its columns need names (8155), each name once (8156); a column list after the alias gives them.
- The `SELECT` reads only the nested statement: no join (10727); no `DISTINCT` (10722); no `TOP`, `OFFSET`, `ORDER
  BY`, `GROUP BY` or `HAVING` (10717); no aggregate (5322) or window function (5329) in its list; no subquery in its
  list or `WHERE` (5323); no `UNION`, `INTERSECT` or `EXCEPT` (10732).
- Only the `SELECT` that is the `INSERT`'s source may have it (10729): not a plain `SELECT`, `SELECT ... INTO`, a
  subquery, a CTE, a `MERGE`'s `USING` (10733) or an `UPDATE`'s `FROM` (10727). One cannot be inside another (10731).
- The `INSERT`'s target cannot have an enabled `INSERT` trigger (355).

## Differences from SQL Server

- SQL Server checks the trigger rules (334, 355) when it compiles the batch: none of the batch's statements runs, and
  a trigger disabled earlier in the same batch still counts. lexdb checks them when the statement runs, so the
  statements before it in the batch have run, and the batch ends there. The other errors on this page come before
  anything runs, as in SQL Server.

## Examples

<!--setup: tsql
CREATE TABLE dbo.item (id int IDENTITY PRIMARY KEY, name nvarchar(20) NOT NULL, qty int DEFAULT 0);
CREATE TABLE dbo.audit (act nvarchar(10), item_id int, old_qty int, new_qty int);
INSERT dbo.item (name, qty) VALUES (N'bolt', 10), (N'nut', 20), (N'gear', 5);
-->

The examples use two tables:

```sql
CREATE TABLE dbo.item (id int IDENTITY PRIMARY KEY, name nvarchar(20) NOT NULL, qty int DEFAULT 0);
CREATE TABLE dbo.audit (act nvarchar(10), item_id int, old_qty int, new_qty int);
INSERT dbo.item (name, qty) VALUES (N'bolt', 10), (N'nut', 20), (N'gear', 5);
```

### A. The new identity values of an INSERT

<!-- example: tsql -->
```sql
INSERT dbo.item (name) OUTPUT INSERTED.* VALUES (N'cog'), (N'axle');
```

```text
id name qty
-- ---- ---
4  cog  0
5  axle 0

(2 rows affected)
```

### B. Before and after in an UPDATE

<!-- example: tsql -->
```sql
UPDATE dbo.item SET qty = qty * 2
OUTPUT INSERTED.id, DELETED.qty AS before, INSERTED.qty AS after, INSERTED.qty - DELETED.qty AS change
WHERE qty > 0;
```

```text
id before after change
-- ------ ----- ------
1  10     20    10
2  20     40    20
3  5      10    5

(3 rows affected)
```

### C. The removed rows of a DELETE

<!-- example: tsql -->
```sql
DELETE FROM dbo.item OUTPUT DELETED.id, UPPER(DELETED.name) AS name WHERE qty = 0;
```

```text
id name
-- ----
4  COG
5  AXLE

(2 rows affected)
```

### D. INTO a table, with a column list

<!-- example: tsql -->
```sql
UPDATE dbo.item SET qty = qty + 1
OUTPUT N'update', INSERTED.id, DELETED.qty, INSERTED.qty INTO dbo.audit
WHERE id = 1;
DELETE FROM dbo.item
OUTPUT N'delete', DELETED.id, DELETED.qty INTO dbo.audit (act, item_id, old_qty)
WHERE name = N'gear';
SELECT * FROM dbo.audit ORDER BY item_id;
```

```text
(1 row affected)

(1 row affected)

act    item_id old_qty new_qty
------ ------- ------- -------
update 1       20      21
delete 3       10      NULL

(2 rows affected)
```

### E. INTO a table variable, from MERGE with the source's columns

<!-- example: tsql -->
```sql
DECLARE @log TABLE (act nvarchar(10), src_id int, id int, name nvarchar(20));
MERGE dbo.item AS t
USING (VALUES (1, N'bolt'), (50, N'pin')) AS s (id, name) ON t.id = s.id
WHEN MATCHED THEN UPDATE SET qty = 0
WHEN NOT MATCHED THEN INSERT (name) VALUES (s.name)
OUTPUT $action, s.id, INSERTED.id, INSERTED.name INTO @log;
SELECT * FROM @log ORDER BY src_id;
```

```text
(2 rows affected)

act    src_id id name
------ ------ -- ----
UPDATE 1      1  bolt
INSERT 50     6  pin

(2 rows affected)
```

### F. INTO a table, and the rows to the client too

<!-- example: tsql -->
```sql
UPDATE dbo.item SET qty = qty + 5
OUTPUT N'update', INSERTED.id, DELETED.qty, INSERTED.qty INTO dbo.audit
OUTPUT INSERTED.id, INSERTED.name, INSERTED.qty
WHERE id = 2;
SELECT * FROM dbo.audit WHERE item_id = 2;
```

```text
id name qty
-- ---- ---
2  nut  45

(1 row affected)

act    item_id old_qty new_qty
------ ------- ------- -------
update 2       40      45

(1 row affected)
```

### G. An UPDATE's output inserted by the statement around it

The `UPDATE` restocks every item; the `INSERT` keeps a history row only for the items that were empty.

<!-- example: tsql -->
```sql
CREATE TABLE dbo.history (item_id int, old_qty int, new_qty int);
INSERT INTO dbo.history (item_id, old_qty, new_qty)
SELECT id, before, after
FROM (UPDATE dbo.item SET qty = qty + 10
      OUTPUT INSERTED.id, DELETED.qty AS before, INSERTED.qty AS after) AS changed
WHERE before = 0;
SELECT * FROM dbo.history ORDER BY item_id;
```

```text
(2 rows affected)

item_id old_qty new_qty
------- ------- -------
1       0       10
6       0       10

(2 rows affected)
```

### H. Errors

<!-- example: tsql -->
```sql
UPDATE dbo.item SET qty = 1 OUTPUT INSERTED.id INTO #missing WHERE id = 1;
GO
UPDATE dbo.item SET qty = 1 OUTPUT item.id WHERE id = 1;
GO
UPDATE dbo.item SET qty = 1 OUTPUT INSERTED.id, (SELECT COUNT(*) FROM dbo.audit) AS audited WHERE id = 1;
GO
INSERT INTO dbo.history (item_id) SELECT id FROM (UPDATE dbo.item SET qty = 1 WHERE id = 1) AS d;
GO
```

```text
Msg 208, Level 16, State 1, Line 1
Invalid object name '#missing'.
Msg 4104, Level 16, State 1, Line 1
The multi-part identifier "item.id" could not be bound.
Msg 10705, Level 15, State 1, Line 1
Subqueries are not allowed in the OUTPUT clause.
Msg 10716, Level 15, State 1, Line 1
A nested INSERT, UPDATE, DELETE, or MERGE statement must have an OUTPUT clause.
```

## See also

[INSERT](insert.md) · [UPDATE](update.md) · [DELETE](delete.md) · [MERGE](merge.md)
