# SQL syntax, CTEs, joins, and set operations

`sqlsh` parses a composable, strictly **read-only** SQL dialect that accepts both traditional `SELECT`-first queries and ergonomic `FROM`-first queries where `SELECT` can appear at the start, middle, end, or be omitted entirely.

## Query grammar

```text
statement:
    query
  | LET ident = query
  | SHOW TABLES
  | { DESCRIBE | DESC } [ schema . ] name

query:
    [ WITH [ RECURSIVE ] cte [, ...] ]
    query_block [ { UNION | INTERSECT | EXCEPT } [ ALL ] query_block ... ]
    [ ORDER BY order_item [, ...] ]
    [ LIMIT expr ] [ OFFSET expr ]

cte:
    name [ ( col_name [, ...] ) ] AS ( query )

query_block:
    [ SELECT [ DISTINCT [ ON ( expr [, ...] ) ] ] select_item [, ...] ]
    [ FROM from_item [ join_clause ... ] ]
    [ WHERE expr ]
    [ GROUP BY { ALL | group_item [, ...] } ]
    [ HAVING expr ]
    [ WINDOW win_name AS ( window_spec ) [, ...] ]
    [ QUALIFY expr ]
    [ ORDER BY order_item [, ...] ]
    [ LIMIT expr ] [ OFFSET expr ]
    -- Note: SELECT may be placed anywhere among these clauses, or omitted for SELECT *

from_item:
    [ LATERAL ] base_from [ MATCH_RECOGNIZE ( ... ) [ [ AS ] alias [ ( col_alias [, ...] ) ] ] ... ]

base_from:
    [ schema . ] table_name [ [ AS ] alias [ ( col_alias [, ...] ) ] ]
  | [ schema . ] func_name ( [ expr [, ...] ] ) [ [ AS ] alias [ ( col_alias [, ...] ) ] ]
  | JSON_TABLE ( ... ) [ [ AS ] alias [ ( col_alias [, ...] ) ] ]
  | ( query ) [ [ AS ] alias [ ( col_alias [, ...] ) ] ]

join_clause:
    , from_item
  | [ INNER | LEFT [ OUTER ] | CROSS ] JOIN from_item [ ON expr ]

order_item:
    expr [ ASC | DESC ] [ NULLS { FIRST | LAST } ]
```

## `FROM`-first and flexible `SELECT`

In an interactive shell, you usually know the data source and filters before deciding which columns to project. `sqlsh` lets you write `SELECT` wherever it reads most naturally — or omit it altogether to mean `SELECT *`:

```sql
-- Standard SELECT-first
SELECT pid, comm, human_bytes(rss_bytes) AS rss
FROM processes
WHERE rss_bytes > mb(50)
ORDER BY rss_bytes DESC
LIMIT 10;

-- FROM-first with SELECT at the end
FROM processes
WHERE rss_bytes > mb(50)
ORDER BY rss_bytes DESC
LIMIT 10
SELECT pid, comm, human_bytes(rss_bytes) AS rss;

-- SELECT omitted (implies SELECT *)
FROM loadavg;
```

### Column alias visibility (Option A)

Aliases introduced in `SELECT` are visible in `WHERE`, `GROUP BY`, `HAVING`, `QUALIFY`, and `ORDER BY` within the same query block (with cycle detection so self-referential aliases report an error):

```sql
FROM files('lexell/cmd', 1)
WHERE kind = 'file' AND size_kb > 100
SELECT name, size / 1024 AS size_kb
ORDER BY size_kb DESC
LIMIT 5;
```

## `WITH` and `WITH RECURSIVE` CTEs

Common Table Expressions can be chained (`WITH a AS (...), b AS (... FROM a ...)`) and may optionally rename output columns (`WITH name(c1, c2) AS (...)`).

`WITH RECURSIVE` executes a base term followed by `UNION` (deduplicating fixpoint) or `UNION ALL` (bounded by a safety limit):

```sql
WITH RECURSIVE fib(n, a, b) AS (
    SELECT 1, 0, 1
    UNION ALL
    SELECT n + 1, b, a + b FROM fib WHERE n < 8
)
FROM fib SELECT n, a AS value;
```

```text
 n │ value
───┼───────
 1 │     0
 2 │     1
 3 │     1
 4 │     2
 5 │     3
 6 │     5
 7 │     8
 8 │    13
(8 rows)
```

## Session tables (`LET`), `SHOW TABLES`, and `DESCRIBE`

`LET` binds the result of a query to an in-memory session variable usable as a table in later queries (across `;`-separated statements in `-c`/`-f`, in the REPL, and persisted between the REPL and `--tui`):

```sql
LET big_src = FROM files('lexell/cmd', 1) WHERE ext = 'lxl' AND size > kb(64);
FROM big_src ORDER BY size DESC LIMIT 5 SELECT name, human_bytes(size) AS sz;
DESCRIBE big_src;
```

- `SHOW TABLES` (or `\tables` / `\dt` in REPL) returns the live catalog table (`schema_name, table_name, kind, columns, description`).
- `DESCRIBE <name>` / `DESC <name>` (or `\d <name>` in REPL) shows columns for any built-in source or session `LET` variable.

## Joins (`INNER`, `LEFT`, `CROSS`, and `LATERAL`)

`sqlsh` supports `INNER JOIN`, `LEFT [OUTER] JOIN`, `CROSS JOIN`, and comma joins, including **SQL `LATERAL` joins** (`CROSS JOIN LATERAL (...)`, `LEFT JOIN LATERAL (...) ON ...`, `JOIN LATERAL (...) ON ...`, `, LATERAL (...)`) and optional `AS alias(col1, col2)` column alias lists.

- **`LATERAL (SELECT ...)` subqueries** can reference columns from any preceding table in the `FROM` clause (and chain across multiple `LATERAL` joins or nest arbitrarily deep); inner table columns shadow outer columns with the same unqualified name. Non-`LATERAL` subqueries only see enclosing outer queries, not left siblings.
- **Table-valued functions and `JSON_TABLE`** are both implicitly lateral (e.g. `JOIN open_files(p.pid) fd ON true`) and also accept explicit `LATERAL`.

```sql
-- LATERAL subqueries: count lines and grab the first public function signature per file
SELECT f.name, lc.lines, m.ln AS first_pub_line, trim(m.txt) AS sig
FROM (
    FROM files('lexell/cmd', 1)
    WHERE kind = 'file' AND name LIKE 'sqlsh%' AND ext = 'lxl'
    ORDER BY size DESC
    LIMIT 3
) f
CROSS JOIN LATERAL (
    SELECT count(*) AS lines FROM lines(f.path)
) lc
LEFT JOIN LATERAL (
    SELECT ln, txt
    FROM lines(f.path) AS l(pth, ln, txt)
    WHERE txt LIKE 'pub fn %' AND txt NOT LIKE 'pub fn (%'
    ORDER BY ln ASC
    LIMIT 1
) m ON true
ORDER BY f.size DESC;
```

```text
       name        │ lines │ first_pub_line │                       sig
───────────────────┼───────┼────────────────┼──────────────────────────────────────────────────
 sqlsh_exec.lxl    │  4460 │             49 │ pub fn newSession(): Session {
 sqlsh_parse.lxl   │  2195 │           2044 │ pub fn parseStmt(sql: &str): Result[Stmt, str] {
 sqlsh_sources.lxl │  1669 │             33 │ pub fn defaultHint(): SourceHint {
(3 rows)
```

```sql
-- Top-N per group via CROSS JOIN LATERAL + ORDER BY + LIMIT + column alias list
WITH staff AS (
    FROM read_csv('staff.csv') SELECT name, dept, salary::int AS sal
)
SELECT d.dept, top_s.who, top_s.pay
FROM (SELECT DISTINCT dept FROM staff) d
CROSS JOIN LATERAL (
    SELECT s.name, s.sal
    FROM staff s
    WHERE s.dept = d.dept
    ORDER BY s.sal DESC, s.name ASC
    LIMIT 1
) AS top_s(who, pay)
ORDER BY d.dept;

-- Every open file descriptor belonging to python3 processes
FROM processes p
JOIN open_files(p.pid) fd ON true
WHERE p.comm = 'python3' AND fd.kind = 'file'
SELECT p.pid, p.comm, fd.fd, fd.path
LIMIT 20;

-- LEFT JOIN keeps left rows even when the lateral function returns 0 rows
FROM processes p
LEFT JOIN open_files(p.pid) fd ON fd.kind = 'socket'
SELECT p.pid, p.comm, count(fd.fd) AS open_sockets
GROUP BY p.pid, p.comm
ORDER BY open_sockets DESC
LIMIT 10;
```

> **Tip:** `WHERE p.pid = 123` on `processes` or `open_files` pushes the PID predicate straight into `/proc` so `sqlsh` avoids scanning every `/proc/<pid>` directory.

## `DISTINCT` and `DISTINCT ON`

- `SELECT DISTINCT ...` removes duplicate output rows (preserving first-seen order unless `ORDER BY` is specified).
- `SELECT DISTINCT ON (expr [, ...]) ...` keeps the **first row** per distinct key tuple according to `ORDER BY`:

```sql
WITH t(dept, name, sal) AS (
    SELECT 'eng',   'Alice', 120 UNION ALL
    SELECT 'eng',   'Carol', 150 UNION ALL
    SELECT 'sales', 'Bob',   90  UNION ALL
    SELECT 'sales', 'Dan',   110
)
FROM t
ORDER BY dept, sal DESC
SELECT DISTINCT ON (dept) dept, name, sal;
```

```text
 dept  │ name  │ sal
───────┼───────┼─────
 eng   │ Carol │ 150
 sales │ Dan   │ 110
(2 rows)
```

## Set operations (`UNION`, `INTERSECT`, `EXCEPT`)

All three SQL set operators support both default deduplicating semantics and bag (`ALL`) semantics. Standard SQL precedence applies: **`INTERSECT` binds tighter than `UNION` and `EXCEPT`**.

```sql
SELECT 1 AS n UNION ALL SELECT 1 AS n UNION ALL SELECT 2 AS n
EXCEPT ALL
SELECT 1 AS n
ORDER BY n;
```

```text
 n
───
 1
 2
(2 rows)
```

## Subqueries

`sqlsh` supports correlated and uncorrelated subqueries in four positions:

- **Derived tables:** `FROM (SELECT ...) sub`
- **Scalar subqueries:** `SELECT name, size - (SELECT avg(size) FROM ls('.')) AS diff FROM ls('.')`
- **`EXISTS` / `NOT EXISTS`:** `WHERE EXISTS (SELECT 1 FROM open_files(p.pid) WHERE kind = 'socket')`
- **`IN` / `NOT IN`:** `WHERE uid IN (SELECT uid FROM users WHERE shell LIKE '%bash')`

## Expressions, operators, casts, and regex

| Category | Syntax | Notes |
|---|---|---|
| Arithmetic | `+`, `-`, `*`, `/`, `%`, unary `-` | Int/float promotion; division by zero errors |
| Concatenation | `a \|\| b` | Coerces non-null operands to text |
| Comparison | `=`, `==`, `!=`, `<>`, `<`, `<=`, `>`, `>=` | Standard SQL 3-valued `NULL` logic |
| Predicates | `IS [NOT] NULL`, `[NOT] BETWEEN a AND b`, `[NOT] IN (...)`, `IS [NOT] JSON` | Three-valued logic |
| Patterns | `LIKE`, `ILIKE`, `NOT LIKE`, `NOT ILIKE` | `%` and `_` wildcards (`ILIKE` is ASCII case-insensitive) |
| Regex | `~` (match), `~*` (case-insensitive), `!~`, `!~*` | Full regex engine (`lib/regex`) |
| Conditionals | `CASE [expr] WHEN ... THEN ... [ELSE ...] END`, `iif(c, a, b)` | Short-circuiting |
| Casts | `expr::int`, `expr::float`, `expr::text`, `expr::bool`, `CAST(expr AS type)` | Essential for numeric columns from `read_csv` |
| JSON operators | `->`, `->>`, `#>`, `#>>`, `@>`, `?` | See [SQL/JSON reference](json.md) |

- **Identifiers:** Unquoted identifiers are case-insensitive; wrap reserved words or names with spaces/punctuation in double quotes (`"my col"`).
- **Strings:** Single-quoted (`'hello'`); escape a literal single quote by doubling it (`'it''s'`).
- **Comments:** `-- single-line` and `/* multi-line */`.
