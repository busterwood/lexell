# sqlsh documentation

`sqlsh` is an in-process, read-only SQL shell for Linux written in Lexell. It runs as a single ~1.9 MB native executable in CLI batch mode (`-c`, `-f`, `--watch`), raw-mode interactive REPL mode, or full-screen `--tui` mode.

For a high-level overview and screenshot tour, start with [SQLSH.md](../../../SQLSH.md).

## Guide & Reference

| Page | What it covers |
|---|---|
| [SQL syntax, CTEs & joins](syntax.md) | Formal query grammar, `FROM`-first and flexible `SELECT` placement, alias visibility, `WITH` / `WITH RECURSIVE`, `LET` session tables, `INNER`/`LEFT`/`CROSS`/lateral joins, `DISTINCT ON`, `UNION`/`INTERSECT`/`EXCEPT`, subqueries, casts, and regex. |
| [Data sources, `/proc`, watch & `inotify`](sources.md) | Every built-in virtual table and table-valued function across `proc.*`, `fs.*`, `sys.*`, `sh.*`, and `json.*` — including volatile periodic `/proc` snapshot streams (`watch_*`), live Linux `inotify` filesystem event streams (`fs.watch` / `watch_fs` / `inotify`), CSV/TSV/JSON/JSONL readers, and predicate/limit pushdown. |
| [Windows, grouping & visual analytics](analytics.md) | Window functions (`OVER`, `WINDOW`, `ROWS`/`RANGE`/`GROUPS` frames, `EXCLUDE`, `IGNORE NULLS`, `QUALIFY`), `GROUP BY ALL`, `ROLLUP`, `CUBE`, `GROUPING SETS`, `GROUPING()`, `FILTER (WHERE ...)`, Unicode `sparkline()` and `bar()`, and statistical aggregates (`median`, `percentile_cont`, `stddev`, `variance`). |
| [Row pattern recognition (`MATCH_RECOGNIZE`)](match-recognize.md) | SQL:2016 `MATCH_RECOGNIZE` NFA engine: full grammar, `PARTITION BY`, `ORDER BY`, `MEASURES` (`RUNNING`/`FINAL`), `ONE ROW` vs `ALL ROWS PER MATCH`, `AFTER MATCH SKIP`, `PATTERN` (`^`, `$`, `|`, `PERMUTE`, `{- -}`, greedy/reluctant quantifiers), `SUBSET`, `DEFINE`, and examples over volatile `/proc` and `inotify` streams. |
| [SQL/JSON reference](json.md) | `read_json`, `read_jsonl`, PostgreSQL-style operators (`->`, `->>`, `#>`, `#>>`, `@>`, `?`), `IS [NOT] JSON`, `JSON_VALUE`, `JSON_QUERY`, `JSON_EXISTS`, `JSON_OBJECT`, `JSON_ARRAY`, `JSON_TABLE`, JSONPath, and JSON set-returning/aggregate functions. |
| [Scalar & aggregate functions](functions.md) | Complete reference of all built-in scalar, aggregate, window, path, size, time, string, regex, visual, statistical, and JSON functions with signatures and examples. |
| [CLI, REPL, TUI & LLM usage](cli-repl-tui.md) | Every command-line flag, output format (`unicode`, `aligned`, `csv`, `tsv`, `json`, `jsonl`, `unaligned`, `html`), `--watch`/`\watch` live mode, Tab autocomplete, full-screen `--tui` workbench (with screenshots, mouse column resizing, JSON inspector, live filter), streaming semantics, and LLM integration (`--help-llm` + agent skill). |

## Live self-documentation

`sqlsh` also exposes its live catalog and compact reference directly from the binary:

```sh
sqlsh --help                       # Concise CLI usage summary
sqlsh --help-full                  # Full 127-line reference (live catalog + dialect + gotchas)
sqlsh --help-llm                   # Alias for --help-full (compact reference for LLMs/tools)
sqlsh -F json -c "SHOW TABLES"     # Live built-in table & function catalog as JSON
sqlsh -c "DESCRIBE processes"      # Exact columns for any table or session LET variable
```
