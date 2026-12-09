# Window functions, grouping extensions, and visual analytics

`sqlsh` includes a full analytical SQL layer: SQL-standard window functions with frames and `QUALIFY`, multi-dimensional grouping (`ROLLUP`, `CUBE`, `GROUPING SETS`, `GROUP BY ALL`, `FILTER`), statistical aggregates, and Unicode terminal charts (`sparkline()` and `bar()`).

---

## 1. Window functions (`OVER`, `WINDOW`, `QUALIFY`)

### Syntax

```text
window_call:
    func_name ( [ args ] )
      [ IGNORE NULLS | RESPECT NULLS ]
      [ FILTER ( WHERE expr ) ]
      OVER { window_name | ( window_spec ) }

window_spec:
    [ base_window_name ]
    [ PARTITION BY expr [, ...] ]
    [ ORDER BY order_item [, ...] ]
    [ { ROWS | RANGE | GROUPS }
        { frame_bound | BETWEEN frame_bound AND frame_bound }
      [ EXCLUDE { CURRENT ROW | GROUP | TIES | NO OTHERS } ] ]

frame_bound:
    UNBOUNDED PRECEDING
  | expr PRECEDING
  | CURRENT ROW
  | expr FOLLOWING
  | UNBOUNDED FOLLOWING
```

### Supported window functions

| Category | Functions |
|---|---|
| Ranking | `row_number()`, `rank()`, `dense_rank()`, `percent_rank()`, `cume_dist()`, `ntile(n)` |
| Navigation / Value | `lag(x [, offset [, default]])`, `lead(x [, offset [, default]])`, `first_value(x)`, `last_value(x)`, `nth_value(x, n)` — all support `IGNORE NULLS` / `RESPECT NULLS` |
| Framed aggregates | `count`, `sum`, `avg`, `min`, `max`, `median`, `percentile_cont(x, p)`, `stddev*`, `var*`, `sparkline`, `string_agg`, `json_agg`, `json_object_agg` — all support `FILTER (WHERE ...)` |

### `QUALIFY` and named `WINDOW`

`QUALIFY` filters rows directly on window results (including `SELECT` aliases), eliminating boilerplate CTE/subquery wrappers. It works on both row-level and grouped queries:

```sql
-- Top 2 largest files per extension with proportional bars, no subquery needed
FROM files('lexell/cmd', 1)
WHERE kind = 'file' AND ext IN ('lxl', 'py')
SELECT ext,
       name,
       human_bytes(size) AS sz,
       row_number() OVER (PARTITION BY ext ORDER BY size DESC) AS rnk,
       bar(size, max(size) OVER (PARTITION BY ext), 10) AS rel
QUALIFY rnk <= 2
ORDER BY ext, rnk;
```

```text
 ext │      name      │    sz     │ rnk │    rel    
─────┼────────────────┼───────────┼─────┼────────────
 lxl │ lexdb_exec.lxl │ 1.4 MiB   │   1 │ ██████████
 lxl │ lexdb_pipe.lxl │ 983.5 KiB │   2 │ ███████▏
 py  │ sqlsh_gate.py  │ 56.1 KiB  │   1 │ ██████████
 py  │ lxa_eval.py    │ 38.8 KiB  │   2 │ ██████▉
(4 rows)
```

Named `WINDOW` clauses let multiple window calls share a specification (and optionally refine it with a frame):

```sql
FROM read_csv('staff.csv')
WINDOW w AS (PARTITION BY dept ORDER BY salary::int DESC)
SELECT dept, name, salary::int AS sal,
       row_number() OVER w AS rn,
       sum(salary::int) OVER (w ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_sal,
       lag(name, 1, '-') OVER w AS higher_peer
ORDER BY dept, rn;
```

### Frame modes and `EXCLUDE`

- **`ROWS`** counts physical rows around the current row.
- **`RANGE`** compares `ORDER BY` key values (supporting numeric offset bounds like `RANGE BETWEEN 10 PRECEDING AND 10 FOLLOWING`).
- **`GROUPS`** counts peer groups of equal `ORDER BY` keys.
- **`EXCLUDE CURRENT ROW` / `EXCLUDE GROUP` / `EXCLUDE TIES`** omits specific rows from the frame (great for leave-one-out averages or neighbor sums).

---

## 2. Grouping extensions & `FILTER`

### `GROUP BY ALL`

Automatically groups by every non-aggregate expression in `SELECT`:

```sql
FROM files('lexell/cmd', 1)
WHERE kind = 'file'
SELECT ext, count(*) AS n, human_bytes(sum(size)) AS total
GROUP BY ALL
ORDER BY sum(size) DESC
LIMIT 6;
```

### `ROLLUP`, `CUBE`, `GROUPING SETS`, `GROUPING()`, and `FILTER`

- **`ROLLUP(a, b, ...)`** produces hierarchical prefixes `(a, b)`, `(a)`, `()`.
- **`CUBE(a, b, ...)`** produces all $2^k$ combinations.
- **`GROUPING SETS((a, b), (a), ())`** specifies explicit grouping sets.
- **`GROUPING(c1, c2, ...)`** returns an integer bitmask where bit `i` is `1` when column `c_i` was rolled up to `NULL` (distinguishing super-aggregate `NULL`s from real `NULL` data).
- **`agg(...) FILTER (WHERE cond)`** restricts an individual aggregate without affecting sibling aggregates.

```sql
FROM files('lexell/cmd', 1)
WHERE kind = 'file' AND ext IN ('lxl', 'py', 'md')
GROUP BY ROLLUP(ext)
SELECT ext,
       count(*) AS files,
       count(*) FILTER (WHERE size > kb(64)) AS over_64k,
       human_bytes(sum(size)) AS total_size,
       GROUPING(ext) AS g
ORDER BY g, sum(size) DESC;
```

```text
 ext  │ files │ over_64k │ total_size │ g
──────┼───────┼──────────┼────────────┼───
 lxl  │   175 │       51 │ 11.3 MiB   │ 0
 py   │    16 │        0 │ 276.3 KiB  │ 0
 md   │     3 │        0 │ 65.8 KiB   │ 0
 NULL │   194 │       51 │ 11.6 MiB   │ 1
(4 rows)
```

---

## 3. Unicode visual charts & statistical aggregates

- **`sparkline(expr)`** (aggregate / window / `MATCH_RECOGNIZE` measure): renders a sequence of numeric values as an 8-level Unicode sparkline (`▁▂▃▄▅▆▇█`). Flat sequences render `▄`; `NULL`s are skipped.
- **`bar(value, max [, width])`** (scalar): renders a proportional Unicode bar using eighth-block characters (`▏▎▍▌▋▊▉█`); `width` defaults to `20` (clamped `1..200`).
- **`median(x)`** and **`percentile_cont(x, p)`**: exact sorted linear interpolation ($p \in [0, 1]$).
- **`stddev(x)` / `stddev_samp(x)`**, **`stddev_pop(x)`**, **`variance(x)` / `var_samp(x)`**, **`var_pop(x)`**: sample (`n - 1`, `NULL` for `n < 2`) and population (`n`) dispersion metrics.

```sql
WITH m(svc, t, ms) AS (
    SELECT 'api', 1, 12 UNION ALL SELECT 'api', 2, 18 UNION ALL
    SELECT 'api', 3, 45 UNION ALL SELECT 'api', 4, 22 UNION ALL SELECT 'api', 5, 14 UNION ALL
    SELECT 'db',  1,  4 UNION ALL SELECT 'db',  2,  5 UNION ALL
    SELECT 'db',  3,  6 UNION ALL SELECT 'db',  4,  5 UNION ALL SELECT 'db',  5,  4
)
FROM m
GROUP BY svc
SELECT svc,
       sparkline(ms) AS latency,
       round(median(ms), 1) AS p50,
       round(percentile_cont(ms, 0.95), 1) AS p95,
       round(stddev(ms), 1) AS sd
ORDER BY svc;
```

```text
 svc │ latency │ p50 │ p95  │  sd 
─────┼─────────┼─────┼──────┼──────
 api │ ▁▂█▃▁   │  18 │ 40.4 │ 13.3
 db  │ ▁▅█▅▁   │   5 │  5.8 │  0.8
(2 rows)
```
