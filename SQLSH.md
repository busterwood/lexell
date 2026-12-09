# sqlsh

**An in-process SQL shell for Linux — `/proc`, live volatile snapshot streams, `inotify`, filesystems, CSV/TSV, full SQL/JSON, `MATCH_RECOGNIZE`, window functions & analytical SQL, streaming execution, and an interactive TUI in one ~1.9 MB executable.**

`sqlsh` is a single-binary, strictly read-only SQL shell written in [Lexell](README.md) for composing queries across Linux process state, directory trees, structured files, and live event streams without `cat | grep | awk | sort | sed` text pipelines or a client-server daemon.

* **Three modes, one executable.** CLI batch & `--watch SEC` live dashboards, raw-mode interactive REPL with Tab autocomplete, and a full-screen Elm-architecture `--tui` workbench with mouse-resizable columns, live filtering, and a JSON inspector.
* **`FROM`-first and flexible `SELECT`.** Put `SELECT` at the start (classic SQL), in the middle (`FROM ... SELECT ... WHERE ...`), at the end (`FROM ... WHERE ... ORDER BY ... LIMIT ... SELECT ...`), or omit `SELECT` completely for `SELECT *`.
* **Built-in Linux, volatile `/proc`, and `inotify` sources.** Query `/proc` (`processes`, `threads`, `open_files`, `env`, `meminfo`, `cpu_stat`, `loadavg`, `mounts`, `sockets`), **periodic volatile `/proc` snapshot streams** (`watch`, `watch_processes`, `watch_meminfo`, `watch_cpu_stat`, `watch_loadavg`, `watch_sockets`), **live Linux `inotify` filesystem event streams** (`fs.watch` / `watch_fs` / `inotify`), `/etc` (`users`, `groups`), `generate_series`, directory walks (`ls`, `files`), file contents (`lines`, `grep`, `read_text`, `read_csv`, `read_json`, `read_jsonl`), `exec(cmd)`, and `stdin()`.
* **Full analytical SQL & pattern matching.** Supports `WITH` / `WITH RECURSIVE` CTEs, `LET` session tables, `INNER` / `LEFT` / `CROSS` joins, correlated lateral functions (`JOIN open_files(p.pid) ON true`), **SQL:2016 `MATCH_RECOGNIZE`**, window functions (`OVER`, `WINDOW`, `QUALIFY`, `ROWS`/`RANGE`/`GROUPS`, `EXCLUDE`, `IGNORE NULLS`), `FILTER (WHERE ...)`, `GROUP BY ALL` / `ROLLUP` / `CUBE` / `GROUPING SETS` / `GROUPING()`, `DISTINCT ON`, `UNION` / `INTERSECT` / `EXCEPT [ALL]`, full SQL/JSON (`->`, `->>`, `@>`, `?`, `IS JSON`, `JSON_VALUE`/`QUERY`/`EXISTS`/`OBJECT`/`ARRAY`/`TABLE`), and Unicode visual/statistical helpers (`sparkline()`, `bar()`, `median()`, `percentile_cont()`, `stddev()`, `variance()`).
* **LLM-friendly by design.** `--help-llm` (alias `--help-full`) emits a compact 127-line specification generated directly from the live catalog, `-F json` / `-F jsonl` produce structured output, and a ready-to-use agent skill is bundled at [.agents/skills/sqlsh/SKILL.md](.agents/skills/sqlsh/SKILL.md).

---

## Documentation

| Page | What it covers |
|---|---|
| [Full `sqlsh` documentation index](lexell/docs/sqlsh/README.md) | Guide map and live self-documentation commands (`--help-llm`, `SHOW TABLES`, `DESCRIBE`). |
| [SQL syntax, CTEs & joins](lexell/docs/sqlsh/syntax.md) | Formal grammar, `FROM`-first & flexible `SELECT`, alias visibility, `WITH` / `WITH RECURSIVE`, `LET`, lateral TVF joins, `DISTINCT ON`, set ops, subqueries, casts, and regex. |
| [Data sources, `/proc`, watch & `inotify`](lexell/docs/sqlsh/sources.md) | Every built-in virtual table & TVF with exact columns, volatile `watch_*` snapshot streams, live Linux `inotify` (`fs.watch` / `watch_fs`), CSV/TSV/JSON/JSONL readers, and pushdown notes. |
| [Windows, grouping & visual analytics](lexell/docs/sqlsh/analytics.md) | Window functions (`OVER`, `WINDOW`, `QUALIFY`, frames, `EXCLUDE`, `IGNORE NULLS`), `GROUP BY ALL`, `ROLLUP`, `CUBE`, `GROUPING SETS`, `FILTER`, Unicode `sparkline()` / `bar()`, and `median`/`percentile_cont`/`stddev`/`variance`. |
| [Row pattern recognition (`MATCH_RECOGNIZE`)](lexell/docs/sqlsh/match-recognize.md) | Complete SQL:2016 `MATCH_RECOGNIZE` syntax & semantics (`PARTITION BY`, `MEASURES`, `RUNNING`/`FINAL`, `ONE ROW`/`ALL ROWS PER MATCH`, `AFTER MATCH SKIP`, `PERMUTE`, `{- -}`, `SUBSET`, `DEFINE`) with examples over static data, `watch_processes`, and `inotify`. |
| [SQL/JSON reference](lexell/docs/sqlsh/json.md) | `read_json` / `read_jsonl`, `->`/`->>`/`#>`/`#>>`/`@>`/`?`, `IS JSON`, `JSON_VALUE`/`QUERY`/`EXISTS`/`OBJECT`/`ARRAY`/`TABLE`, JSONPath, and JSON set-returning/aggregate helpers. |
| [Scalar & aggregate functions](lexell/docs/sqlsh/functions.md) | Complete function reference across aggregates, visual/size/path/time helpers, strings, regex, math, null handling, and casts. |
| [CLI, REPL, TUI & LLM usage](lexell/docs/sqlsh/cli-repl-tui.md) | Every CLI flag, output format, `--watch` / `\watch`, REPL meta-commands, full-screen `--tui` keybindings & mouse controls, streaming semantics, and LLM integration. |

---

## Quick start

From the repository root:

```sh
lexell/compiler/out/lxlc lexell/cmd/sqlsh.lxl -O -o lexell/cmd/out/sqlsh

# Full-screen interactive TUI workbench
./lexell/cmd/out/sqlsh --tui

# Interactive REPL (with Tab autocomplete)
./lexell/cmd/out/sqlsh

# One-shot query (add -F json / -F jsonl / -F csv for structured output)
./lexell/cmd/out/sqlsh -c "FROM files('lexell/cmd', 1) WHERE ext = 'lxl' ORDER BY size DESC LIMIT 8 SELECT name, human_bytes(size) AS size, perm"

# Live refreshing CLI dashboard (every 0.5s)
./lexell/cmd/out/sqlsh --watch 0.5 -c "FROM processes ORDER BY rss_bytes DESC LIMIT 12 SELECT pid, comm, human_bytes(rss_bytes) AS rss, bar(rss_bytes, max(rss_bytes) OVER (), 16) AS mem"

# Complete compact reference for humans & LLMs
./lexell/cmd/out/sqlsh --help-llm
```

---

## Full-screen TUI tour (`--tui` / `\tui`)

Built with Lexell's TUI framework (`tui`, `tui_tea`, `tui_textarea`, `tui_widgets`) in [sqlsh_tui.lxl](lexell/cmd/sqlsh_tui.lxl), the TUI lets you browse built-in sources and `LET` variables on the left, edit multi-line SQL with Tab completion at top right, and explore/sort/filter/resize/inspect results below. See [CLI, REPL & TUI guide](lexell/docs/sqlsh/cli-repl-tui.md) for every shortcut.

### Three-pane workbench with inline Unicode bars

![Full-screen sqlsh TUI showing Sources catalog sidebar, SQL editor, and Results grid with bar()](lexell/docs/sqlsh/sqlsh-tui-workbench.png)

### Floating Tab autocomplete in the SQL editor

![Floating Tab autocomplete popup completing proc.* tables in the SQL editor](lexell/docs/sqlsh/sqlsh-tui-autocomplete.png)

### Live row filtering (`f`), sorting (`s`/`S`), and mouse-resizable columns

Drag any column's `│` divider left/right (double-click or `=` to auto-fit; `[`/`]` via keyboard) — custom widths persist across re-runs and 2s auto-refreshes (`A`):

![Live grid filtering (FILT:sqlsh) and ascending column sort indicator](lexell/docs/sqlsh/sqlsh-tui-filter.png)

### Cell & JSON inspector modal (`v` / `Enter`)

Press `v` or `Enter` on any cell to inspect its full text — JSON objects and arrays are automatically pretty-printed, scrollable, and copyable (`c`):

![Cell inspector modal pretty-printing a JSON object over a dimmed backdrop](lexell/docs/sqlsh/sqlsh-tui-inspect.png)

---

## CLI, REPL & analytical SQL tour

### `MATCH_RECOGNIZE`, volatile `/proc` snapshots, and Unicode sparklines

Run SQL:2016 row pattern matching over static tables, periodic `watch_*` `/proc` streams, or live Linux `inotify` events — and visualize trends right in the terminal with `sparkline()` and `bar()`:

![MATCH_RECOGNIZE V-shape sparkline and volatile watch_loadavg output](lexell/docs/sqlsh/sqlsh-match-sparkline.png)

```sql
-- Sample /proc every 0.5s for 10 snapshots and spot processes whose RSS rises steadily
FROM watch_processes(0.5, 10) MATCH_RECOGNIZE (
    PARTITION BY pid
    ORDER BY sample_no
    MEASURES
        FIRST(comm)            AS comm,
        FIRST(A.rss_bytes)     AS start_rss,
        LAST(GROW.rss_bytes)   AS end_rss,
        sparkline(U.rss_bytes) AS rss_trend,
        count(*)               AS streak
    ONE ROW PER MATCH
    PATTERN (A GROW+ $)
    SUBSET U = (A, GROW)
    DEFINE GROW AS GROW.rss_bytes > PREV(GROW.rss_bytes)
)
WHERE end_rss > start_rss;

-- Watch a directory via Linux inotify for 10s and detect atomic editor renames by cookie
SELECT * FROM inotify('.', 10) MATCH_RECOGNIZE (
    ORDER BY seq
    MEASURES
        FIRST(MF.path)   AS from_path,
        LAST(MT.path)    AS to_path,
        FIRST(MF.cookie) AS rename_cookie
    ONE ROW PER MATCH
    PATTERN (MF MT)
    DEFINE
        MF AS event = 'MOVED_FROM' AND cookie > 0,
        MT AS event = 'MOVED_TO'   AND cookie = MF.cookie
);
```

See [Row pattern recognition (`MATCH_RECOGNIZE`)](lexell/docs/sqlsh/match-recognize.md) and [Data sources (`watch_*` & `inotify`)](lexell/docs/sqlsh/sources.md).

### Finding and sorting files with `FROM`-first syntax

![Interactive sqlsh session listing the largest .lxl files in lexell/cmd using FROM-first syntax and human_bytes](lexell/docs/sqlsh/sqlsh-files.png)

### Inspecting `/proc` with middle-`SELECT` alias visibility

![Interactive sqlsh session querying proc.processes and proc.meminfo](lexell/docs/sqlsh/sqlsh-proc.png)

### Cross-file `grep` with CTEs (`WITH`)

![Interactive sqlsh session counting public functions across sqlsh*.lxl using grep and a WITH CTE](lexell/docs/sqlsh/sqlsh-grep-cte.png)

### Session variables (`LET`), `\vars`, and expanded display (`\x`)

![Interactive sqlsh session saving a LET variable, listing \vars, and toggling \x expanded mode](lexell/docs/sqlsh/sqlsh-repl-let.png)

### Window functions, `QUALIFY`, `ROLLUP`, and SQL/JSON

```sql
-- Top 2 largest files per extension with proportional bars, no subquery needed
FROM files('lexell/cmd', 1)
WHERE kind = 'file' AND ext IN ('lxl', 'py')
SELECT ext, name, human_bytes(size) AS sz,
       row_number() OVER (PARTITION BY ext ORDER BY size DESC) AS rnk,
       bar(size, max(size) OVER (PARTITION BY ext), 10) AS rel
QUALIFY rnk <= 2
ORDER BY ext, rnk;

-- Directory breakdown with ROLLUP subtotals, grand total, and FILTER counts
FROM files('lexell/cmd', 1)
WHERE kind = 'file' AND ext IN ('lxl', 'py', 'md')
GROUP BY ROLLUP(ext)
SELECT ext, count(*) AS files,
       count(*) FILTER (WHERE size > kb(64)) AS over_64k,
       human_bytes(sum(size)) AS total_size,
       GROUPING(ext) AS g
ORDER BY g, sum(size) DESC;

-- Expand nested JSON arrays into relational rows with JSON_TABLE
FROM read_json('config.json') c,
     JSON_TABLE(c.services, '$[*]' COLUMNS (
         idx  FOR ORDINALITY,
         name TEXT PATH '$.name',
         port INT  PATH '$.port' DEFAULT 80 ON EMPTY
     )) svc
SELECT svc.idx, svc.name, svc.port;
```

See [Windows, grouping & visual analytics](lexell/docs/sqlsh/analytics.md) and [SQL/JSON reference](lexell/docs/sqlsh/json.md).

---

## Scope, streaming, and relationship to BusyBox

`sqlsh` is **not** a replacement for POSIX `ash` scripts or file-mutating coreutils (`cp`, `mv`, `rm`, `chmod`, `kill`, `tar`):

* Strictly **read-only** on `/proc` and the filesystem.
* **Lazy streaming & early stop:** `fs.grep`, `fs.lines`, `fs.files`, `fs.watch` (`inotify`), `proc.watch*`, `sys.generate_series`, `sh.stdin`, and `sh.exec` pull lazily and stop immediately once `OFFSET + LIMIT` matching rows are emitted (killing spawned `exec` children and closing kernel `inotify` descriptors automatically).
* **Bounded Top-K sorting:** Un-grouped `ORDER BY ... LIMIT N` queries maintain a bounded size-`N` (`+ OFFSET`) heap over the stream.

Where `sqlsh` shines is interactive diagnostics, ad-hoc reporting, and structured composition — joining live `/proc`, `inotify`, directory trees, logs, CSV/TSV, and JSON in one place — alongside [BusyBox](lexell/busybox/README.md) (`exec(...)`, `stdin()`, `!cmd`).

---

## Testing

```sh
python3 lexell/cmd/sqlsh_gate.py
```

The gate suite ([sqlsh_gate.py](lexell/cmd/sqlsh_gate.py)) builds `sqlsh` natively with `-O` and runs every CLI, streaming, SQL/JSON, window, `MATCH_RECOGNIZE`, volatile `/proc`, `inotify`, autocomplete, and offscreen TUI test with `LXL_CHECK=1` leak detection enabled.
