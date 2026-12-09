# sqlsh

**An in-process SQL shell for Linux — `/proc`, filesystems, CSV/TSV, full SQL/JSON, window functions & analytical SQL, streaming execution, and an interactive TUI in one ~1.7 MB executable.**

`sqlsh` is a single-binary SQL shell written in [Lexell](README.md) for composing queries across Linux process state, directory trees, and structured or line-oriented files without `cat | grep | awk | sort | sed` text-parsing pipelines or a client-server daemon.

* **In-process, no daemon.** Runs directly in your terminal with `cd`, `pwd`, `!cmd`, and sub-10 ms startup; queries execute in memory over typed values (`int`, `float`, `bool`, `text`, `NULL`).
* **`FROM`-first and flexible `SELECT`.** Put `SELECT` at the start (classic SQL), in the middle (`FROM ... SELECT ... WHERE ...`), at the end (`FROM ... WHERE ... ORDER BY ... LIMIT ... SELECT ...`), or omit `SELECT` completely for `SELECT *`.
* **Built-in Linux & file sources.** Query `/proc` (`processes`, `threads`, `open_files`, `env`, `meminfo`, `cpu_stat`, `loadavg`, `mounts`, `sockets`), **volatile time-series `/proc` snapshot streams** (`watch(src, sec [, count])`, `watch_processes`, `watch_meminfo`, `watch_cpu_stat`, `watch_loadavg`, `watch_sockets`), **live Linux `inotify` filesystem event streams** (`fs.watch` / `watch_fs` / `inotify`), `/etc` (`users`, `groups`), `generate_series`, directory walks (`ls`, `files`), file contents (`lines`, `grep`, `read_text`, `read_csv`, `read_json`, `read_jsonl`), `exec(cmd)`, and `stdin()`.
* **Composable analytical SQL & pattern matching.** Supports `WITH` / `WITH RECURSIVE` CTEs, `LET` session tables, `INNER` / `LEFT` / `CROSS` joins, correlated lateral functions (`JOIN open_files(p.pid)`), **SQL:2016 `MATCH_RECOGNIZE` row pattern recognition** (`PARTITION BY`, `ORDER BY`, `MEASURES`, `ONE ROW`/`ALL ROWS PER MATCH`, `AFTER MATCH SKIP`, `PERMUTE`, `{- -}`, `SUBSET`, `PREV`/`NEXT`/`FIRST`/`LAST`/`CLASSIFIER()`/`MATCH_NUMBER()`/`RUNNING`/`FINAL`), window functions (`OVER`, `WINDOW`, `QUALIFY`), `FILTER (WHERE ...)`, `GROUP BY ALL` / `ROLLUP` / `CUBE` / `GROUPING SETS` / `GROUPING()`, `DISTINCT ON (...)`, `UNION` / `INTERSECT` / `EXCEPT [ALL]`, subqueries (`IN`, `EXISTS`, scalar), regex (`~`, `~*`), and Unicode visual/stat helpers (`sparkline()`, `bar()`, `median()`, `percentile_cont()`, `stddev()`, `variance()`).

---

## Quick start

From the repository root:

```sh
lexell/compiler/out/lxlc lexell/cmd/sqlsh.lxl -O -o lexell/cmd/out/sqlsh

# Interactive REPL
./lexell/cmd/out/sqlsh

# One-shot query
./lexell/cmd/out/sqlsh -c "FROM files('lexell/cmd', 1) WHERE ext = 'lxl' ORDER BY size DESC LIMIT 8 SELECT name, human_bytes(size) AS size, perm"

# Query passed via stdin
./lexell/cmd/out/sqlsh <<'EOF'
FROM meminfo
WHERE key IN ('MemTotal', 'MemAvailable')
ORDER BY kb DESC
SELECT key, human_bytes(bytes) AS size
EOF
```

---

## A tour

### Finding and sorting files without `find | xargs stat | sort -h`

`FROM`-first queries let you filter and sort first, then append `SELECT` at the end once you know which columns you want (or leave `SELECT` off entirely for `SELECT *`):

![Interactive sqlsh session listing the largest .lxl files in lexell/cmd using FROM-first syntax and human_bytes](lexell/docs/sqlsh/sqlsh-files.png)

In the interactive REPL, lines ending in `\` or with unclosed `(` / quotes continue onto `...>`, and complete single-line queries run immediately on Enter without a trailing `;`.

### Inspecting `/proc` with middle-`SELECT` alias visibility

`SELECT` can also sit right after `FROM` so computed aliases (like `rss_mb`) are immediately visible to `WHERE` and `ORDER BY`:

![Interactive sqlsh session querying proc.processes and proc.meminfo](lexell/docs/sqlsh/sqlsh-proc.png)

### Cross-file `grep` with CTEs (`WITH`)

`grep(path_or_glob, regex)` searches across files, directories, or `**` globs, and `WITH` CTEs let you aggregate or join results without temporary files:

![Interactive sqlsh session counting public functions across sqlsh*.lxl using grep and a WITH CTE](lexell/docs/sqlsh/sqlsh-grep-cte.png)

### Session variables (`LET`), `\vars`, and expanded display (`\x`)

Save intermediate results across prompts with `LET`, inspect them with `\vars`, and toggle vertical record display with `\x`:

![Interactive sqlsh session saving a LET variable, listing \vars, and toggling \x expanded mode](lexell/docs/sqlsh/sqlsh-repl-let.png)

---

## Replacing Unix text pipelines

| Task | Traditional pipeline | `sqlsh` |
|---|---|---|
| Top 10 processes by RSS | `ps -eo pid,user,rss,comm --sort=-rss \| head -11` | `FROM processes ORDER BY rss_bytes DESC LIMIT 10 SELECT pid, user, human_bytes(rss_bytes) AS rss, comm` |
| Open log files per process | `lsof \| awk '$9 ~ /^\/var\/log/ ...'` | `FROM processes p JOIN open_files(p.pid) fd ON true WHERE fd.path LIKE '/var/log/%' SELECT p.pid, p.comm, fd.fd, fd.path` |
| Listening TCP sockets | `ss -tlnp \| awk ...` | `FROM sockets WHERE proto LIKE 'tcp%' AND state = 'LISTEN' ORDER BY local_port SELECT proto, local_addr, local_port, uid` |
| Files > 10 MiB under `/var/log` | `find /var/log -type f -size +10M -exec ls -lh {} +` | `FROM files('/var/log') WHERE kind = 'file' AND size > mb(10) ORDER BY size DESC SELECT path, human_bytes(size) AS size` |
| Grep across code with per-file counts | `grep -rnE '^pub fn ' lexell/cmd \| cut -d: -f1 \| sort \| uniq -c` | `FROM grep('lexell/cmd/*.lxl', '^pub fn ') GROUP BY path ORDER BY n DESC SELECT basename(path) AS file, count(*) AS n` |
| Filter piped text | `cat app.log \| grep -n ERROR` | `cat app.log \| sqlsh -c "FROM stdin() WHERE line ~ 'ERROR' SELECT line_no, line"` |
| Join CSV with JSON | Python / `awk` / `jq` script | `FROM read_csv('people.csv') p LEFT JOIN read_json('depts.json') d ON p.dept = d.dept SELECT p.name, d.floor` |

---

## Flexible `SELECT` syntax

Within a query block, `FROM` (plus any `JOIN`s) stays together as the source clause, and `SELECT` can go anywhere around the remaining clauses (`WHERE`, `GROUP BY`, `HAVING`, `ORDER BY`, `LIMIT`, `OFFSET`):

```sql
-- 1. Classic SQL
SELECT name, size FROM ls('.') WHERE kind = 'file' ORDER BY size DESC LIMIT 5

-- 2. SELECT omitted (implicit SELECT *)
FROM ls('.') WHERE kind = 'file' ORDER BY size DESC LIMIT 5

-- 3. SELECT in the middle (aliases like kb are visible in WHERE and ORDER BY)
FROM ls('.') SELECT name, size / 1024 AS kb WHERE kb > 10 ORDER BY kb DESC

-- 4. SELECT at the end (ORDER BY can still sort on unprojected columns like size)
FROM ls('.') WHERE kind = 'file' ORDER BY size DESC LIMIT 5 SELECT name, perm
```

At most one `SELECT`, `WHERE`, `GROUP BY`, `HAVING`, `ORDER BY`, `LIMIT`, and `OFFSET` is allowed per query block.

---

## Built-in tables and functions

Unqualified aliases (`processes`, `ls`, `files`, `grep`, `lines`, `sockets`, `meminfo`, etc.) work in `FROM` without typing the schema prefix. Run `SHOW TABLES` or `\tables` inside `sqlsh` for the live catalog.

### `/proc` and system tables

| Table / Function | Columns | Notes |
|---|---|---|
| `proc.processes` (`processes`, `ps`) | `pid, ppid, uid, user, state, threads, priority, nice, virt_bytes, rss_bytes, shr_bytes, utime, stime, comm, cmdline, is_kthread` | Running processes (pushes down `WHERE pid = N`) |
| `proc.threads` (`threads`) | `pid, tgid, ppid, uid, user, state, threads, priority, nice, virt_bytes, rss_bytes, shr_bytes, utime, stime, comm, cmdline, is_thread, is_kthread` | All processes and threads |
| `proc.open_files([pid])` (`open_files`, `lsof`) | `pid, fd, path, kind` | Open fds via `/proc/<pid>/fd` (pushes down `WHERE pid = N`) |
| `proc.env([pid])` | `pid, name, value` | Process environment from `/proc/<pid>/environ` |
| `proc.meminfo` (`meminfo`) | `key, kb, bytes` | `/proc/meminfo` |
| `proc.cpu_stat` (`cpu_stat`) | `cpu, user, nice, system, idle, iowait, irq, softirq, steal, guest` | Cumulative jiffy counters from `/proc/stat` |
| `proc.loadavg` (`loadavg`) | `one, five, fifteen, running, entities` | `/proc/loadavg` |
| `proc.mounts` (`mounts`) | `device, mountpoint, fstype, options, dump_freq, pass_no` | `/proc/mounts` |
| `proc.sockets` (`sockets`, `ss`) | `proto, state, local_addr, local_port, remote_addr, remote_port, uid, inode, path` | `/proc/net/{tcp,tcp6,udp,udp6,unix}` |
| `proc.watch(source, interval_sec? [, count?])` (`watch`) | `sample_no, elapsed_ms, <source columns>` | Streaming periodic `/proc` snapshots (`processes`, `threads`, `meminfo`, `cpu_stat`, `loadavg`, `sockets`; lazy on `LIMIT`) |
| `proc.watch_processes(interval_sec? [, count?])` (`watch_processes`, `watch_ps`) | `sample_no, elapsed_ms, <processes columns>` | Periodic process snapshots every `interval_sec` seconds (e.g. `0.5`; unlimited when `count` omitted) |
| `proc.watch_meminfo(interval_sec? [, count?])` (`watch_meminfo`) | `sample_no, elapsed_ms, key, kb, bytes` | Periodic `/proc/meminfo` snapshots |
| `proc.watch_cpu_stat(interval_sec? [, count?])` (`watch_cpu_stat`) | `sample_no, elapsed_ms, cpu, user, nice, system, idle, iowait, irq, softirq, steal, guest` | Periodic `/proc/stat` snapshots |
| `proc.watch_loadavg(interval_sec? [, count?])` (`watch_loadavg`) | `sample_no, elapsed_ms, one, five, fifteen, running, entities` | Periodic `/proc/loadavg` snapshots |
| `proc.watch_sockets(interval_sec? [, count?])` (`watch_sockets`) | `sample_no, elapsed_ms, <sockets columns>` | Periodic socket table snapshots |
| `proc.watch_threads(interval_sec? [, count?])` (`watch_threads`) | `sample_no, elapsed_ms, <threads columns>` | Periodic thread snapshots |
| `sys.users` (`users`) | `username, uid, gid, gecos, home, shell` | `/etc/passwd` |
| `sys.groups` (`groups`) | `name, gid, members` | `/etc/group` |
| `sys.env` (`env`) | `name, value` | Current shell environment |
| `sys.tables` (`tables`) | `schema_name, table_name, kind, columns, description` | Built-in catalog |
| `sys.generate_series(start, stop [, step])` (`generate_series`) | `value` | Streaming integer series (lazy on `LIMIT`) |

### Filesystem, file contents, and shell bridges

| Table / Function | Columns | Notes |
|---|---|---|
| `fs.ls([path])` (`ls`) | `name, path, kind, size, mtime, mode, perm, uid, gid, ino, nlink, ext` | Non-recursive listing (defaults to `.`) |
| `fs.files([root [, max_depth]])` (`files`) | `name, path, dir, ext, kind, size, mtime, mode, perm, uid, gid, ino, nlink` | Recursive walk (defaults to `.`, skips unreadable dirs) |
| `fs.lines(path)` (`lines`) | `path, line_no, line` | Lines of a text file |
| `fs.grep(path_or_glob, pattern)` (`grep`) | `path, line_no, line` | Regex search across a file, directory, or `**` glob |
| `fs.read_text(path)` (`read_text`) | `path, size, content` | Whole file content as text |
| `fs.read_csv(path [, delim])` (`read_csv`) | *header columns* | CSV / `.tsv` parsed via header row |
| `fs.read_json(path)` (`read_json`) | *inferred keys* | JSON object or array of objects |
| `fs.read_jsonl(path)` (`read_jsonl`) | *inferred keys* | Newline-delimited JSON |
| `fs.watch([path [, duration_sec [, max_depth [, events]]]])` (`watch_fs`, `inotify`) | `seq, elapsed_ms, ts, event, events, path, dir, name, is_dir, cookie, wd, mask` | Live Linux `inotify` stream (recursive up to `max_depth`, auto-watches new subdirs, lazy on `LIMIT`) |
| `sh.exec(cmd)` (`exec`) | `line_no, line` | Stdout lines from `/bin/sh -c cmd` |
| `sh.stdin()` (`stdin`) | `line_no, line` | Lines from piped standard input |
| `json_each(doc)` / `json_each_text(doc)` | `key, value` | Expand top-level JSON object (`jsonb_each*` aliases supported) |
| `json_array_elements(doc)` / `..._text(doc)` | `value` | Expand JSON array into rows (`jsonb_array_elements*` supported) |
| `json_object_keys(doc)` | `key` | Keys of a JSON object (`jsonb_object_keys` supported) |
| `jsonb_path_query(doc, path [, vars])` | `value` | Evaluate JSONPath expression returning one row per match |

### CSV and TSV files (`read_csv`)

`fs.read_csv(path [, delim])` (or unqualified `read_csv`) reads delimited text files using the first row as column headers:

* **CSV with headers:** `FROM read_csv('people.csv') SELECT name, salary::int AS salary` — header names become SQL columns, non-null cells load as `text` (cast numeric columns with `::int` / `::float`), and null or missing trailing cells become `NULL`. A header row is currently required.
* **TSV files:** `FROM read_csv('data.tsv') SELECT *` automatically selects tab-separated parsing whenever `path` ends with `.tsv` (and no explicit delimiter is passed).
* **Custom delimiters:** Pass a single-character string as the second argument, e.g. `read_csv('data.psv', '|')`. Because SQL single-quoted strings treat backslashes literally, use a `.tsv` filename (rather than `'\t'`) for tab-separated input.
* **CSV/TSV output:** Use `-F csv` / `-F tsv` on the CLI or `\format csv` / `\format tsv` in the REPL.

### SQL/JSON queries, operators, and `JSON_TABLE`

`sqlsh` includes full SQL:2016/2023 SQL/JSON and PostgreSQL-style JSON operators and helpers:

* **Operators & predicates:** `->`, `->>`, `#>`, `#>>`, `@>` (containment), `?` (key/element existence), `x::json` / `x::jsonb`, `IS [NOT] JSON [VALUE | OBJECT | ARRAY | SCALAR] [WITH [UNIQUE] KEYS]`.
* **SQL/JSON functions:**
  * `JSON_VALUE(doc, path [PASSING ...] [RETURNING type] [ON EMPTY] [ON ERROR])`
  * `JSON_QUERY(doc, path [PASSING ...] [WITH [CONDITIONAL|UNCONDITIONAL] WRAPPER | WITHOUT WRAPPER] [OMIT|KEEP QUOTES] [ON EMPTY] [ON ERROR])`
  * `JSON_EXISTS(doc, path [PASSING ...] [ON ERROR])`
  * `JSON_OBJECT('k': v, ... [ABSENT|NULL ON NULL] [WITH|WITHOUT UNIQUE KEYS])`
  * `JSON_ARRAY(v1, ... [ABSENT|NULL ON NULL])`
  * `JSON_TABLE(doc, path [PASSING ...] [ON ERROR] COLUMNS (ord FOR ORDINALITY, col type [FORMAT JSON] PATH '...', flag bool EXISTS PATH '...', NESTED PATH '...' COLUMNS (...)))` — works standalone in `FROM` or correlated across rows via `JOIN`.
* **PostgreSQL-compatible scalar helpers & aggregates:** `json_typeof`, `json_array_length`, `json_strip_nulls`, `json_pretty`, `jsonb_set`, `jsonb_path_exists`, `jsonb_path_match`, `jsonb_path_query_first`, `jsonb_path_query_array`, `json_build_object`, `json_build_array`, `json_agg` / `jsonb_agg`, `json_object_agg` / `jsonb_object_agg`.

```sql
-- Shred nested arrays from a JSON file on disk with correlated JSON_TABLE
FROM read_text('orders.json') f
JOIN JSON_TABLE(
    f.content, '$.orders[*]'
    COLUMNS (
        ord FOR ORDINALITY,
        order_id int PATH '$.id',
        customer text PATH '$.customer.name',
        has_rush bool EXISTS PATH '$.tags[*] ? (@ == "rush")',
        NESTED PATH '$.items[*]' COLUMNS (sku text PATH '$.sku', qty int PATH '$.qty')
    )
) t ON true
SELECT t.order_id, t.customer, t.has_rush, t.sku, t.qty;

-- Extract, filter with JSONPath variables across all .json files in a directory
FROM files('.') f
JOIN read_text(f.path) r ON true
WHERE f.ext = 'json'
  AND r.content IS JSON OBJECT
  AND JSON_EXISTS(r.content, '$.items[*] ? (@.qty >= $min)' PASSING 5 AS min)
SELECT f.name AS file,
       JSON_VALUE(r.content, '$.customer.name') AS customer,
       r.content::jsonb -> 'customer' ->> 'tier' AS tier;
```

### `MATCH_RECOGNIZE` row pattern recognition, volatile `/proc` & `inotify` streams

`sqlsh` includes an explicit-stack NFA `MATCH_RECOGNIZE` engine (`sqlsh_match`) that works over static tables, CSV/JSON files, periodic volatile `watch_*` `/proc` streams, AND live Linux `inotify` (`fs.watch` / `watch_fs`) filesystem streams:

* **Full pattern algebra:** concatenation, alternation (`|`), anchors (`^`, `$`), `PERMUTE(A, B, ...)`, `{- ... -}` exclusions, greedy and reluctant quantifiers (`*`, `+`, `?`, `{n}`, `{n,}`, `{n,m}`, `{,m}`, `*?`, `+?`, `??`, `{...}?`).
* **Clauses:** `PARTITION BY`, `ORDER BY`, `MEASURES` (with `RUNNING` / `FINAL`), `ONE ROW PER MATCH`, `ALL ROWS PER MATCH [SHOW EMPTY MATCHES | OMIT EMPTY MATCHES | WITH UNMATCHED ROWS]`, `AFTER MATCH SKIP (PAST LAST ROW | TO NEXT ROW | TO [FIRST | LAST] var)`, `SUBSET`, and `DEFINE`.
* **Navigation & match functions:** `PREV(expr [, offset [, default]])`, `NEXT(...)`, `FIRST(expr [, offset])`, `LAST(...)`, `CLASSIFIER([var])`, `MATCH_NUMBER()`, plus any aggregate (including `sparkline()`, `median()`, `stddev()`) scoped per pattern variable or `SUBSET`.

```sql
-- Sample /proc every 0.5s for 10 snapshots and spot processes whose RSS rises cleanly
FROM watch_processes(0.5, 10) MATCH_RECOGNIZE (
    PARTITION BY pid
    ORDER BY sample_no
    MEASURES
        FIRST(comm) AS comm,
        FIRST(A.rss_bytes) AS start_rss,
        LAST(GROW.rss_bytes) AS end_rss,
        sparkline(U.rss_bytes) AS rss_trend,
        count(*) AS streak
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
        FIRST(MF.path) AS from_path,
        LAST(MT.path) AS to_path,
        FIRST(MF.cookie) AS rename_cookie
    ONE ROW PER MATCH
    PATTERN (MF MT)
    DEFINE
        MF AS event = 'MOVED_FROM' AND cookie > 0,
        MT AS event = 'MOVED_TO' AND cookie = MF.cookie
);
```

### Window functions, `QUALIFY`, `ROLLUP`/`CUBE`, and set operations

* **Window functions (`sqlsh_window`):** `row_number()`, `rank()`, `dense_rank()`, `percent_rank()`, `cume_dist()`, `ntile(n)`, `lag(x [, offset [, default]])`, `lead(...)`, `first_value(x)`, `last_value(x)`, `nth_value(x, n)` (all supporting `IGNORE NULLS` / `RESPECT NULLS`), plus framed aggregates (`count`, `sum`, `avg`, `min`, `max`, `string_agg`, `json_agg`, `json_object_agg` with `FILTER (WHERE ...)`).
* **Frames & named windows:** `OVER ([w] [PARTITION BY ...] [ORDER BY ...] [ROWS | RANGE | GROUPS BETWEEN ... AND ...] [EXCLUDE CURRENT ROW | GROUP | TIES | NO OTHERS])` and `WINDOW w AS (...)`.
* **`QUALIFY <cond>`:** Filter rows directly on window results (works on both row-level and grouped queries, including `SELECT` aliases).
* **Grouping extensions & filters:** `FILTER (WHERE ...)` on aggregates, `GROUP BY ALL`, `GROUP BY ROLLUP(...)`, `CUBE(...)`, `GROUPING SETS(...)`, and `GROUPING(col, ...)` bitmasks.
* **Set operations & `DISTINCT ON`:** `SELECT DISTINCT ON (expr, ...)` and `UNION` / `INTERSECT` / `EXCEPT [ALL]` (`INTERSECT` binds tighter than `UNION` / `EXCEPT`).

```sql
-- Top 2 memory-hungriest processes per user without needing a subquery or CTE
FROM processes
SELECT user, pid, comm, human_bytes(rss_bytes) AS rss,
       row_number() OVER (PARTITION BY user ORDER BY rss_bytes DESC) AS rnk
QUALIFY rnk <= 2
ORDER BY user, rnk;

-- Directory breakdown with subtotals, grand total, and FILTER counts
FROM files('lexell/cmd')
GROUP BY ROLLUP(kind, ext)
SELECT kind, ext,
       count(*) AS entries,
       count(*) FILTER (WHERE size > kb(32)) AS over_32k,
       human_bytes(sum(size)) AS total_size,
       GROUPING(kind, ext) AS gmask
ORDER BY gmask, kind, total_size DESC;
```

### Scalar and aggregate functions

* **Aggregates & visual analytics:** `count(*)`, `count(x)`, `count(DISTINCT x)`, `sum`, `avg`, `min`, `max`, `sparkline(x)` (renders Unicode `▁▂▃▄▅▆▇█` trendlines per group/window/match), `median(x)`, `percentile_cont(x, p)`, `stddev` / `stddev_samp` / `stddev_pop`, `variance` / `var_samp` / `var_pop`, `string_agg` / `group_concat`, `json_agg` / `jsonb_agg`, `json_object_agg` / `jsonb_object_agg`.
* **Strings, bars & regex:** `bar(val, max [, width])` (renders proportional Unicode bars `█▉...`), `lower`, `upper`, `trim`, `ltrim`, `rtrim`, `length`, `octet_length`, `substr` / `substring`, `replace`, `split_part`, `concat`, `contains`, `starts_with`, `ends_with`, `regexp_extract`, `regexp_replace`, plus `LIKE`, `ILIKE`, `~`, `~*`, `!~`, `!~*`.
* **Paths, sizes & time:** `basename`, `dirname`, `ext`, `human_bytes`, `kb`, `mb`, `gb`, `now()`, `strftime(epoch [, fmt])`.
* **JSON, math & null handling:** `json_get(str, key...)`, `json_type(str)`, `json_typeof`, `json_array_length`, `json_strip_nulls`, `json_pretty`, `jsonb_set`, `jsonb_path_*`, `abs`, `floor`, `ceil`, `round`, `coalesce`, `ifnull`, `nullif`, `iif`, `typeof`, `to_int`, `to_float`, `to_str`, `CAST(x AS type)`, `x::type`.

---

## CLI options and interactive commands

### Command-line flags

* `-c`, `--command SQL` — Execute `;`-separated SQL statements and exit (can be repeated, or pre-load in `--tui`)
* `-f`, `--file FILE` — Execute SQL statements from a file and exit (or pre-load in `--tui`)
* `-T`, `--tui` — Launch the full-screen `tui_tea` TUI workbench
* `-F`, `--format FMT` — `unicode` (default), `aligned`, `csv`, `tsv`, `json`, `jsonl`, `unaligned`, `html`
* `-x`, `--expanded` — Vertical record display
* `-H`, `--no-header` / `-t` — Omit headers and row-count footer
* `-q`, `--quiet` — Omit row-count footer and `LET` status messages
* `--timing` — Print query execution time
* `-w`, `--watch SEC` — Re-run `-c` / `-f` queries every `SEC` seconds (supports floats like `0.5`)
* `-n`, `--count N` — Stop `--watch` after `N` refreshes
* `-h`, `--help` — Show concise CLI usage summary
* `--help-full` / `--help-llm` / `--reference` — Print complete token-efficient reference (live table catalog with exact columns, SQL dialect, functions, gotchas, and examples) suitable for humans and LLMs

When neither `-c` nor `-f` is given and stdin is not a terminal, `sqlsh` reads SQL statements from stdin. When `-c` or `-f` *is* given and stdin is piped, stdin is exposed as `stdin()`.

### Interactive REPL commands & line editing

* **Tab autocomplete** ([sqlsh_complete.lxl](lexell/cmd/sqlsh_complete.lxl)):
  * Tables & functions after `FROM` / `JOIN` / `\d` (including `proc.*`, `fs.*`, `sys.*`, `sh.*`, CTEs, and session `LET` variables)
  * Column names inferred from the `FROM` / `JOIN` tables (including alias-qualified `p.<Tab>` and multi-line queries)
  * Filesystem path completion inside `'...'` string literals and after `cd `
  * REPL meta-commands (`\tables`, `\format <fmt>`, `\vars`, `\x`, `\timing`, `\q`)
  * Multiple matches expand the longest common prefix on the first `Tab` and list candidates on the next
* **Line editor & history:** `Left`/`Right`/`Home`/`End`, `Up`/`Down` command history, `Ctrl+A`/`E`/`K`/`U`/`W`/`L`, `Ctrl+C` (cancel current buffer), `Ctrl+D` (exit on empty line)
* `cd [DIR]`, `pwd`, `! <shell command>` — Navigate directories or shell out to `/bin/sh`
* `\tables` / `\dt` / `SHOW TABLES` — List built-in tables and functions
* `\d <name>` / `DESCRIBE <name>` — Describe a built-in source or session `LET` variable
* `\vars` — List session `LET` variables
* `\format <fmt>`, `\x`, `\timing`, `\watch [sec] <sql>`, `\tui`, `help` / `help full` / `?`, `exit` / `quit` / `\q`

An agent skill for LLMs is also bundled at [.agents/skills/sqlsh/SKILL.md](.agents/skills/sqlsh/SKILL.md).

### Full-screen TUI mode (`--tui` / `\tui`)

Built with Lexell's TUI framework (`tui`, `tui_tea`, `tui_textarea`, `tui_widgets`) in [sqlsh_tui.lxl](lexell/cmd/sqlsh_tui.lxl):

```sh
./lexell/cmd/out/sqlsh --tui
./lexell/cmd/out/sqlsh --tui -c "FROM proc.processes ORDER BY rss_bytes DESC LIMIT 50"
```

* **Three-pane layout:** toggleable `Sources` catalog sidebar (`proc.*`, `fs.*`, `sys.*`, `sh.*`, `json.*`, and session `LET` vars), multi-line `SQL` editor with a floating `Tab` autocomplete popup, and a scrollable/clickable `Results` grid.
* **Grid tools:** sort ascending/descending (`s` / `S` or click column header), resize columns by dragging any `│` divider (double-click divider or press `=` to auto-fit, `[`/`]` to adjust via keyboard; custom widths persist across refreshes), live row filter (`f`), substring search (`/` with `n`/`N`), export visible rows to `.csv`/`.tsv`/`.json`/`.jsonl` (`e`), copy cell to clipboard (`c`), inspect cell / pretty-print JSON (`v` / `Enter`), and 2s auto-refresh (`A` / `Ctrl+T`) for live `/proc` views.
* **Key navigation:** `F2` / `Shift+Tab` cycles panes, `Ctrl+B` toggles the `Sources` drawer, `F1` shows all keybindings, `Ctrl+Q` quits (preserving `LET` vars when entered via `\tui` from the REPL).

---

## Scope, streaming, and relationship to BusyBox

`sqlsh` is **not** a replacement for POSIX `ash` scripts or file-mutating coreutils (`cp`, `mv`, `rm`, `chmod`, `kill`, `tar`):

* `sqlsh` is strictly **read-only** on `/proc` and the filesystem.
* **Lazy streaming & early stop:** `fs.grep`, `fs.lines`, `fs.files`, `sh.stdin`, `sh.exec`, and `fs.read_jsonl` stream lazily using 64 KiB buffered readers / pipes (`io.Reader`, `proc.PipeReader`). Queries without `GROUP BY`, `DISTINCT`, or `ORDER BY` stop pulling from the source immediately once `OFFSET + LIMIT` post-`WHERE` / post-`JOIN` rows are found (and terminate spawned `exec` processes on early exit, so `FROM exec('yes ...') LIMIT N` and infinite piped `stdin()` finish immediately).
* **Bounded Top-K sorting:** Un-grouped `ORDER BY ... LIMIT N` queries maintain a bounded size-`N` (`+ OFFSET`) heap over the stream rather than sorting all input rows.
* Unbounded queries (`GROUP BY`, `DISTINCT`, `UNION`, `LET`, or `SELECT` with no `LIMIT`) materialize retained rows in memory.

Where `sqlsh` shines is interactive diagnostics, ad-hoc reporting, and structured composition — joining live `/proc`, directory trees, logs, CSV/TSV, and JSON in one place — alongside [BusyBox](lexell/busybox/README.md) (`exec(...)`, `stdin()`, `!cmd`).

---

## Testing

```sh
python3 lexell/cmd/sqlsh_gate.py
```

The gate suite ([sqlsh_gate.py](lexell/cmd/sqlsh_gate.py)) builds `sqlsh` natively with `-O` and runs every test with `LXL_CHECK=1` leak detection enabled.
