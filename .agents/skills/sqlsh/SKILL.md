---
name: sqlsh
description: >-
  Query Linux /proc, filesystems, live inotify events, CSV/TSV, JSON/JSONL, log files,
  and shell command outputs using sqlsh (in-process read-only SQL shell with FROM-first
  syntax, MATCH_RECOGNIZE, window functions, SQL/JSON, and streaming LIMIT). Use when
  inspecting processes, sockets, open files, directory trees, structured data files, or
  volatile system/file event streams with SQL instead of ad-hoc awk/grep/jq pipelines.
---

# Using `sqlsh`

`sqlsh` is a single-binary, strictly **read-only** SQL shell for Linux built in Lexell.

## 1. Locate or Build `sqlsh`

- Prefer `sqlsh` on `PATH`, or `./lexell/cmd/out/sqlsh` inside the `lexell` repository.
- If `./lexell/cmd/out/sqlsh` is missing in the `lexell` repo, build it with:
  ```sh
  ./lexell/compiler/out/lxlc lexell/cmd/sqlsh.lxl -O -o lexell/cmd/out/sqlsh
  ```

## 2. Discover Live Schemas & Full Dialect

Always prefer machine-readable output (`-F json` or `-F jsonl`) when consuming results programmatically:

```sh
sqlsh --help-llm                        # Full compact reference: every table, column, function & gotcha
sqlsh -F json -c "SHOW TABLES"          # Live table & TVF catalog as JSON
sqlsh -F json -c "DESCRIBE processes"   # Exact columns for any table or LET variable
```

## 3. Critical Rules & Gotchas

1. **Strictly read-only:** No `CREATE`, `INSERT`, `UPDATE`, or `DELETE`. Use `WITH [RECURSIVE]` CTEs or `LET name = <query>;` for intermediate results across `;`-separated statements.
2. **CSV columns are TEXT:** `read_csv(path [, delim])` returns every column as text; cast numeric columns with `col::int` or `col::float` before sorting or arithmetic.
3. **Correlated `LATERAL` joins:** Use `CROSS JOIN LATERAL (SELECT ...) AS alias(c1, c2)`, `LEFT JOIN LATERAL (...) alias ON true`, or `, LATERAL (...)` for correlated subqueries (e.g. Top-N per group). Table-valued functions (`JOIN open_files(p.pid) fd ON true`) and `JSON_TABLE` are also implicitly lateral.
4. **Bare `env` vs `proc.env`:** Unqualified `env` is `sys.env` (shell environment); use `proc.env([pid])` for process environments.
5. **Streaming & bounded windows:**
   - `grep`, `lines`, `files`, `exec`, `stdin`, `generate_series`, `watch_*`, and `inotify` stream lazily and stop immediately once `LIMIT` (+ `OFFSET`) is satisfied.
   - When combining `watch_*` or `inotify` with `GROUP BY`, `ORDER BY`, or `MATCH_RECOGNIZE`, always pass a finite `count` (e.g. `watch_processes(0.5, 6)`) or `duration_sec` (e.g. `inotify('.', 5)`).
   - `WHERE pid = N` pushes down directly into `/proc` readers (`processes`, `open_files`, `env`, `watch_processes`).

## 4. Common Recipes

```sh
# Top processes by memory (JSON)
sqlsh -F json -c "FROM processes ORDER BY rss_bytes DESC LIMIT 10 SELECT pid, user, comm, rss_bytes, human_bytes(rss_bytes) AS rss"

# File sizes / mounts / host / hashes
sqlsh -F json -c "FROM df SELECT mountpoint, human_bytes(total_bytes) AS total, pct_used"
sqlsh -F json -c "FROM du('$HOME/Work', 1) ORDER BY bytes DESC LIMIT 10"
sqlsh -F json -c "FROM files('.') WHERE kind = 'file' LIMIT 20 SELECT path, size, file_sha256(path) AS sha256"

# Open sockets, interfaces, diskstats, or sysctl
sqlsh -F json -c "FROM net.interfaces SELECT iface, state, ipv4, rx_bytes, tx_bytes"
sqlsh -F json -c "FROM proc.diskstats SELECT device, reads_ok, writes_ok, io_ms"
sqlsh -F json -c "FROM proc.sysctl('kernel') LIMIT 20"
sqlsh -F json -c "FROM open_files(1234) WHERE kind = 'file' SELECT fd, path"
sqlsh -F json -c "FROM sockets WHERE state = 'LISTEN' SELECT proto, local_addr, local_port, uid"

# Recursive directory breakdown with ROLLUP and FILTER
sqlsh -F json -c "FROM files('.') GROUP BY ROLLUP(kind, ext) SELECT kind, ext, count(*) AS n, sum(size) AS bytes, GROUPING(kind, ext) AS g"

# Fast streaming regex search across files (stops early at LIMIT)
sqlsh -F json -c "FROM grep('src/**/*.lxl', 'fn main') LIMIT 20 SELECT path, line_no, line"

# CSV analytics with QUALIFY (top 2 per group)
sqlsh -F json -c "FROM read_csv('data.csv') SELECT dept, name, salary::int AS sal, row_number() OVER (PARTITION BY dept ORDER BY salary::int DESC) AS rnk QUALIFY rnk <= 2"

# SQL/JSON, YAML, and compressed archives (.gz/.zst/.tar)
sqlsh -F json -c "FROM read_json('package.json') SELECT name, scripts->>'test' AS test_cmd"
sqlsh -F json -c "FROM read_yaml('config.yaml') SELECT *"
sqlsh -F json -c "FROM read_jsonl('events.jsonl.gz') WHERE payload->>'level' = 'error' LIMIT 50"
sqlsh -F json -c "FROM tar('bundle.tar.gz', '*.log') ORDER BY size DESC LIMIT 10"

# Volatile /proc sampling with sparkline trend & delta
sqlsh -c "FROM watch_processes(0.5, 6) GROUP BY pid, comm HAVING max(rss_bytes) > min(rss_bytes) SELECT pid, comm, sparkline(rss_bytes) AS trend, human_bytes(max(rss_bytes)-min(rss_bytes)) AS delta"

# Live Linux inotify + MATCH_RECOGNIZE atomic rename detection
sqlsh -F json -c "SELECT * FROM inotify('.', 5) MATCH_RECOGNIZE (ORDER BY seq MEASURES FIRST(MF.path) AS src, LAST(MT.path) AS dst, FIRST(MF.cookie) AS cookie ONE ROW PER MATCH PATTERN (MF MT) DEFINE MF AS event = 'MOVED_FROM' AND cookie > 0, MT AS event = 'MOVED_TO' AND cookie = MF.cookie)"
```
