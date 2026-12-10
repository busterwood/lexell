# sqlsh

**An in-process, read-only SQL shell for Linux — query `/proc`, `/sys`, network interfaces, live `inotify` & `tail` streams, files, `.gz`/`.zst`/`.tar` archives, CSV/TSV, JSON/YAML, and commands from one ~1.8 MiB binary (`1.65 MiB` stripped with `-Os`) written in [Lexell](README.md).**

![Full-screen sqlsh TUI showing Sources catalog sidebar, SQL editor, and Results grid with inline Unicode bars](lexell/docs/sqlsh/sqlsh-tui-workbench.png)

* **Three modes:** CLI batch & `--watch` dashboards, raw-mode REPL with Tab autocomplete, and a full-screen `--tui` workbench with mouse-resizable columns, wrapped/scrollable `F1` help, live filter/sort, and JSON cell inspector.
* **`FROM`-first SQL:** Put `SELECT` at the start, middle, or end — or omit it for `SELECT *`. Includes `WITH [RECURSIVE]`, `LET`, SQL `LATERAL` joins + `AS alias(c1, c2)` column lists, window functions + `QUALIFY`, `ROLLUP`/`CUBE`, SQL/JSON, and SQL:2016 `MATCH_RECOGNIZE`.
* **Live streams, archives & system inspection:** `/proc` (`processes`, `diskstats`, `cpuinfo`, `sysctl`), `net.{interfaces,routes,arp}`, `sys.info` (`uname`/`uptime`), periodic `watch_*` streams, Linux `inotify` (`fs.watch`) & `fs.tail`, `df`/`du`, streaming `.gz`/`.zst`/`fs.tar`/`read_yaml`, file hashes, `$VAR`/`~/` path expansion, plus `sparkline()` and `bar()`.
* **Built for humans and LLMs:** `-F json`/`jsonl`/`csv`, `--help-llm` live catalog reference, and a bundled agent skill at [.agents/skills/sqlsh/SKILL.md](.agents/skills/sqlsh/SKILL.md).

---

## Documentation

| Page | What it covers |
|---|---|
| [Documentation index](lexell/docs/sqlsh/README.md) | Guide map and live self-documentation (`--help-llm`, `SHOW TABLES`, `DESCRIBE`). |
| [SQL syntax, CTEs & joins](lexell/docs/sqlsh/syntax.md) | Formal grammar, `FROM`-first `SELECT`, CTEs, `LET`, `LATERAL` joins + `AS t(c1, c2)`, `DISTINCT ON`, set ops, regex, and casts. |
| [Data sources, `/proc`, `net.*`, archives & `tail`](lexell/docs/sqlsh/sources.md) | Every `proc.*`, `net.*`, `fs.*`, `sys.*`, `sh.*`, and `json.*` source — `watch_*`, `inotify`, `tail`, `df`/`du`, `.gz`/`.zst`/`tar`, YAML, and `$VAR`/`~/` paths. |
| [Windows, grouping & visual analytics](lexell/docs/sqlsh/analytics.md) | Window functions (`OVER`, `WINDOW`, `QUALIFY`, frames), `ROLLUP`/`CUBE`/`FILTER`, `sparkline()`, `bar()`, and stats. |
| [Row pattern recognition (`MATCH_RECOGNIZE`)](lexell/docs/sqlsh/match-recognize.md) | SQL:2016 `MATCH_RECOGNIZE` grammar, clauses, and examples over static data, `watch_processes`, and `inotify`. |
| [SQL/JSON reference](lexell/docs/sqlsh/json.md) | `read_json`/`read_jsonl`, `->`/`->>`/`@>`/`?`, `IS JSON`, `JSON_VALUE`/`QUERY`/`EXISTS`/`OBJECT`/`ARRAY`/`TABLE`, and JSONPath. |
| [Scalar & aggregate functions](lexell/docs/sqlsh/functions.md) | Scalar, aggregate, visual, path/env, hashing (`md5`/`sha256`/`file_sha256`), encoding (`base64`/`hex`), and time helpers. |
| [CLI, REPL, TUI & LLM usage](lexell/docs/sqlsh/cli-repl-tui.md) | All CLI flags, output formats, `--watch`, REPL commands, TUI keybindings/mouse controls, streaming, and LLM usage. |

---

## Quick start

```sh
lexell/compiler/out/lxlc lexell/cmd/sqlsh.lxl -O -o lexell/cmd/out/sqlsh

./lexell/cmd/out/sqlsh --tui                         # Full-screen TUI workbench
./lexell/cmd/out/sqlsh                               # Interactive REPL
./lexell/cmd/out/sqlsh -F json -c "FROM processes ORDER BY rss_bytes DESC LIMIT 5 SELECT pid, comm, rss_bytes"
./lexell/cmd/out/sqlsh --watch 0.5 -c "FROM loadavg" # Live refresh every 0.5s
./lexell/cmd/out/sqlsh --help-llm                    # Compact reference for humans & LLMs
```

---

## More TUI views (`--tui` / `\tui`)

Built with Lexell's TUI framework in [sqlsh_tui.lxl](lexell/cmd/sqlsh_tui.lxl). See [CLI, REPL & TUI guide](lexell/docs/sqlsh/cli-repl-tui.md) for every shortcut.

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

### `LATERAL` joins, compressed archives, `tail`, and BusyBox-style system tables

```sql
-- LATERAL join: count lines and grab the first public function in the largest files
SELECT f.name, lc.lines, m.ln AS first_pub_line, trim(m.txt) AS sig
FROM (FROM files('$HOME/Work', 2) WHERE ext = 'lxl' ORDER BY size DESC LIMIT 3) f
CROSS JOIN LATERAL (SELECT count(*) AS lines FROM lines(f.path)) lc
LEFT JOIN LATERAL (
    SELECT ln, txt FROM lines(f.path) AS l(pth, ln, txt)
    WHERE txt LIKE 'pub fn %' ORDER BY ln ASC LIMIT 1
) m ON true;

-- Disk space (df), directory totals (du), compressed tarballs, and SHA-256 checksums
FROM df ORDER BY pct_used DESC SELECT mountpoint, fstype, human_bytes(total_bytes) AS total, pct_used;
FROM fs.tar('release.tar.gz', '**/*.log') ORDER BY size DESC LIMIT 20;
FROM files('.') WHERE kind = 'file' LIMIT 10 SELECT path, size, file_sha256(path) AS sha256;

-- Network interfaces, kernel sysctl, and live log tailing with rotation support
FROM net.interfaces SELECT iface, state, mtu, ipv4, ipv6, human_bytes(rx_bytes) AS rx;
FROM fs.tail('/var/log/app.log') WHERE line LIKE '%ERROR%' LIMIT 20;
```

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

`sqlsh` is **not** a replacement for POSIX `ash` scripts or file-/process-mutating coreutils (`cp`, `mv`, `rm`, `chmod`, `kill`, `mkdir`, `tar -x/-c`):

* Strictly **read-only** on `/proc`, `/sys`, network state, and the filesystem (covering read-only BusyBox equivalents like `ps`, `lsof`, `ss`, `df`, `du`, `ls`, `find`, `grep`, `cat`/`zcat`, `tail -F`, `tar -t`, `sha256sum`, `base64`, `readlink`, `uname`, `uptime`, `ifconfig`, `route`, `arp`, `iostat`, `lscpu`, and `sysctl` in-process).
* **Lazy streaming & early stop:** `fs.grep`, `fs.lines`, `fs.files`, `fs.tar`, `fs.tail`, `fs.watch` (`inotify`), `proc.watch*`, `sys.generate_series`, `sh.stdin`, and `sh.exec` pull lazily (auto-decompressing `.gz`/`.zst` streams on the fly) and stop immediately once `OFFSET + LIMIT` matching rows are emitted — killing spawned `exec` children and closing kernel `inotify` descriptors automatically.
* **Bounded Top-K sorting:** Un-grouped `ORDER BY ... LIMIT N` queries maintain a bounded size-`N` (`+ OFFSET`) heap over the stream.

Where `sqlsh` shines is interactive diagnostics, ad-hoc reporting, and structured composition — joining live `/proc`, `net.*`, `inotify`, `tail`, directory trees, `.tar.gz`/`.zst` archives, YAML, CSV/TSV, and JSON in one place — alongside [BusyBox](lexell/busybox/README.md) (`exec(...)`, `stdin()`, `!cmd`).

---

## Testing

```sh
python3 lexell/cmd/sqlsh_gate.py
```

The gate suite ([sqlsh_gate.py](lexell/cmd/sqlsh_gate.py)) builds `sqlsh` natively with `-O` and runs every CLI, streaming, SQL/JSON, window, `MATCH_RECOGNIZE`, volatile `/proc`, `inotify`, autocomplete, and offscreen TUI test with `LXL_CHECK=1` leak detection enabled.
