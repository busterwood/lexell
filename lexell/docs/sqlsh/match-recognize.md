# Row pattern recognition (`MATCH_RECOGNIZE`)

`MATCH_RECOGNIZE` finds sequences of rows matching a regular expression pattern over any input source in `FROM`: tables, CTEs, subqueries, CSV/JSON files, volatile `/proc` `watch_*` snapshot streams, or live Linux `inotify` filesystem event streams.

**Follows:** SQL:2016 row pattern recognition (feature R010), powered by an explicit-stack NFA bytecode VM (`sqlsh_match.lxl`) with zero-width loop protection.

## Syntax

```text
from_item MATCH_RECOGNIZE (
    [ PARTITION BY expr [, ...] ]
    [ ORDER BY order_item [, ...] ]
    [ MEASURES [ RUNNING | FINAL ] expr [ AS ] alias [, ...] ]
    [ ONE ROW PER MATCH
    | ALL ROWS PER MATCH [ SHOW EMPTY MATCHES | OMIT EMPTY MATCHES | WITH UNMATCHED ROWS ] ]
    [ AFTER MATCH SKIP { PAST LAST ROW | TO NEXT ROW | TO [ FIRST | LAST ] var_or_subset } ]
    PATTERN ( pattern )
    [ SUBSET name = ( var [, ...] ) [, ...] ]
    [ DEFINE var AS condition [, ...] ]
) [ [ AS ] alias ]

pattern:
    term [ term ... ] [ | pattern ]

term:
    { var | ^ | $ | ( pattern ) | {- pattern -} | PERMUTE ( pattern [, ...] ) } [ quantifier ]

quantifier:
    { * | + | ? | {n} | {n,} | {,m} | {n,m} } [ ? ]
```

## Clauses & semantics

- **`PARTITION BY`** — partitions the input rows and runs the NFA independently per partition (`MATCH_NUMBER()` resets to `1` per partition).
- **`ORDER BY`** — orders rows inside each partition before matching (stable sort with `ASC`/`DESC` and `NULLS FIRST`/`NULLS LAST`).
- **`MEASURES`** — defines output columns computed per match (every measure requires an alias):
  - `MATCH_NUMBER()` — 1-based match index within the current partition (`NULL` for unmatched rows).
  - `CLASSIFIER([var_or_subset])` — uppercase pattern variable name mapped to the current row (or the last row mapped to `var_or_subset`).
  - `PREV(expr [, offset [, default]])` / `NEXT(expr [, offset [, default]])` — physical navigation relative to the current row (or last row of a qualified variable).
  - `FIRST(expr [, offset])` / `LAST(expr [, offset])` — logical navigation over matched rows (optionally scoped to a pattern variable or `SUBSET`, e.g. `FIRST(A.day)`, `LAST(DOWN.price, 1)`).
  - `RUNNING` / `FINAL` — controls whether expressions and aggregates see rows up to the current row (`RUNNING`, default in `ALL ROWS PER MATCH`) or across the entire match (`FINAL`, default in `ONE ROW PER MATCH`). Can be mixed inside one expression (e.g. `FINAL count(*) - RUNNING count(*)`).
  - Any aggregate — `count`, `sum`, `avg`, `min`, `max`, `sparkline`, `median`, `percentile_cont`, `stddev*`, `var*`, `string_agg`, `json_agg` (with optional `FILTER (WHERE ...)`) — scoped to a pattern variable or `SUBSET` when qualified (e.g. `sparkline(U.rss_bytes)`).
- **`ONE ROW PER MATCH`** *(default)* — emits one summary row per match containing `[PARTITION BY columns..., MEASURES...]`.
- **`ALL ROWS PER MATCH`** — emits one row per matched input row containing `[PARTITION BY columns..., ORDER BY columns..., MEASURES..., remaining input columns...]`:
  - `SHOW EMPTY MATCHES` *(default)* — emits one row with `NULL` input columns for empty matches.
  - `OMIT EMPTY MATCHES` — skips 0-row matches.
  - `WITH UNMATCHED ROWS` — emits rows that did not participate in any match, with `NULL` measures (`MATCH_NUMBER()` and `CLASSIFIER()` are `NULL`).
- **`AFTER MATCH SKIP`** — where the next match attempt begins:
  - `PAST LAST ROW` *(default)* — after the end of the current match.
  - `TO NEXT ROW` — at `start + 1` (overlapping search).
  - `TO FIRST var` / `TO LAST var` (`TO var` = `TO LAST var`) — at the first or last row mapped to `var` (or `SUBSET`). Raises an error if the target lands on the start row of the current match.
- **`PATTERN`** — NFA regular expression over pattern variables:
  - `A B` concatenation, `A | B` alternation, `^` partition start, `$` partition end.
  - `{- P -}` exclusion: rows matched inside `{- ... -}` still participate in `DEFINE` and `MEASURES`, but are omitted from `ALL ROWS PER MATCH` output.
  - `PERMUTE(P1, P2, ...)` — tries all permutations in canonical left-to-right lexical order (up to 5 items).
  - Quantifiers `*`, `+`, `?`, `{n}`, `{n,}`, `{,m}`, `{n,m}` are greedy by default; append `?` (`*?`, `+?`, `??`, `{n,m}?`) for reluctant matching.
- **`SUBSET u = (a, b)`** — defines a union of pattern variables usable in `MEASURES`, `DEFINE`, and `AFTER MATCH SKIP`.
- **`DEFINE`** — boolean predicate per pattern variable. Any variable used in `PATTERN` without a `DEFINE` entry defaults to `TRUE`.

---

## Examples

### 1. Classic V-shape detection with overlapping peaks and `sparkline()`

`AFTER MATCH SKIP TO LAST UP` lets consecutive V-shapes share a peak row, and `SUBSET U = (A, DOWN, UP)` feeds all rows of each V-shape directly into `sparkline(U.p)`:

```sql
WITH ticker(d, p) AS (
    SELECT 1, 10 UNION ALL SELECT 2, 7  UNION ALL SELECT 3, 5 UNION ALL
    SELECT 4, 8  UNION ALL SELECT 5, 12 UNION ALL SELECT 6, 6 UNION ALL
    SELECT 7, 9  UNION ALL SELECT 8, 14
)
SELECT * FROM ticker MATCH_RECOGNIZE (
    ORDER BY d
    MEASURES
        FIRST(A.d)    AS start_day,
        LAST(DOWN.d)  AS bottom_day,
        min(DOWN.p)   AS bottom_p,
        LAST(UP.d)    AS peak_day,
        max(UP.p)     AS peak_p,
        sparkline(U.p) AS shape,
        MATCH_NUMBER() AS mno
    ONE ROW PER MATCH
    AFTER MATCH SKIP TO LAST UP
    PATTERN (A DOWN+ UP+)
    SUBSET U = (A, DOWN, UP)
    DEFINE
        DOWN AS DOWN.p < PREV(DOWN.p),
        UP   AS UP.p   > PREV(UP.p)
);
```

```text
 start_day │ bottom_day │ bottom_p │ peak_day │ peak_p │ shape │ mno
───────────┼────────────┼──────────┼──────────┼────────┼───────┼─────
         1 │          3 │        5 │        5 │     12 │ ▆▃▁▄█ │   1
         5 │          6 │        6 │        8 │     14 │ ▆▁▄█  │   2
(2 rows)
```

![MATCH_RECOGNIZE V-shape sparkline and volatile watch_loadavg output](sqlsh-match-sparkline.png)

### 2. `ALL ROWS PER MATCH`, `RUNNING` vs `FINAL`, and `{- ... -}` exclusion

Here `{- LO? -}` matches an optional leading low value (`v < 10`) so `U = (LO, HI)` includes it in `sum(U.v)`, while excluding the `LO` row itself from the emitted rows:

```sql
WITH ev(grp, t, v) AS (
    SELECT 's1', 1,  5 UNION ALL SELECT 's1', 2, 15 UNION ALL
    SELECT 's1', 3, 20 UNION ALL SELECT 's1', 4,  2 UNION ALL
    SELECT 's2', 1, 10 UNION ALL SELECT 's2', 2, 12
)
SELECT grp, t, cls, mno, run_sum, fin_sum, v
FROM ev MATCH_RECOGNIZE (
    PARTITION BY grp
    ORDER BY t
    MEASURES
        CLASSIFIER()      AS cls,
        MATCH_NUMBER()    AS mno,
        RUNNING sum(U.v)  AS run_sum,
        FINAL   sum(U.v)  AS fin_sum
    ALL ROWS PER MATCH
    PATTERN ({- LO? -} HI{2})
    SUBSET U = (LO, HI)
    DEFINE
        LO AS v < 10,
        HI AS v >= 10
)
ORDER BY grp, t;
```

```text
 grp │ t │ cls │ mno │ run_sum │ fin_sum │ v 
─────┼───┼─────┼─────┼─────────┼─────────┼────
 s1  │ 2 │ HI  │   1 │      20 │      40 │ 15
 s1  │ 3 │ HI  │   1 │      40 │      40 │ 20
 s2  │ 1 │ HI  │   1 │      10 │      22 │ 10
 s2  │ 2 │ HI  │   1 │      22 │      22 │ 12
(4 rows)
```

### 3. Volatile `/proc` monitoring: spot processes with steadily growing RSS

Combine `watch_processes(interval_sec, count)` with `MATCH_RECOGNIZE` to detect processes whose resident memory rises across consecutive snapshots:

```sql
FROM watch_processes(0.5, 10) MATCH_RECOGNIZE (
    PARTITION BY pid
    ORDER BY sample_no
    MEASURES
        FIRST(comm)             AS comm,
        FIRST(A.rss_bytes)      AS start_rss,
        LAST(GROW.rss_bytes)    AS end_rss,
        sparkline(U.rss_bytes)  AS rss_trend,
        count(*)                AS streak
    ONE ROW PER MATCH
    PATTERN (A GROW+ $)
    SUBSET U = (A, GROW)
    DEFINE
        GROW AS GROW.rss_bytes > PREV(GROW.rss_bytes)
)
WHERE end_rss > start_rss
ORDER BY end_rss - start_rss DESC;
```

### 4. Live Linux `inotify`: detect atomic editor saves & renames by kernel `cookie`

Editors commonly save atomically by writing a temp file and calling `rename(2)`, which emits `MOVED_FROM` immediately followed by `MOVED_TO` sharing the same non-zero kernel `cookie`:

```sql
SELECT * FROM inotify('.', 10) MATCH_RECOGNIZE (
    ORDER BY seq
    MEASURES
        FIRST(MF.path)   AS from_path,
        LAST(MT.path)    AS to_path,
        FIRST(MF.cookie) AS rename_cookie,
        MATCH_NUMBER()   AS mno
    ONE ROW PER MATCH
    PATTERN (MF MT)
    DEFINE
        MF AS event = 'MOVED_FROM' AND cookie > 0,
        MT AS event = 'MOVED_TO'   AND cookie = MF.cookie
);
```
