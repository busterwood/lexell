# CLI options, REPL, full-screen TUI, streaming, and LLM integration

`sqlsh` runs in three modes from the same single executable: **CLI batch/watch**, **raw-mode interactive REPL**, and **full-screen `--tui` workbench**.

---

## 1. Command-line flags

```text
sqlsh [OPTIONS] [SCRIPT_FILE ...]
```

| Flag | Description |
|---|---|
| `-c`, `--command SQL` | Execute `;`-separated SQL statements and exit (repeatable; also pre-loads SQL in `--tui`) |
| `-f`, `--file FILE` | Execute SQL statements from `FILE` and exit (positional file arguments also work) |
| `-T`, `--tui` | Launch the full-screen interactive TUI workbench |
| `-F`, `--format FMT` | Output format: `unicode` (default), `aligned`, `csv`, `tsv`, `json`, `jsonl`, `unaligned`, `html` |
| `-x`, `--expanded` | Expanded vertical record display (one `column │ value` line per field) |
| `-H`, `--no-header`, `-t` | Omit headers and row-count footer (tuples-only) |
| `-q`, `--quiet` | Omit row-count footer and `LET` status lines |
| `--timing` | Print query execution time |
| `-w`, `--watch SEC` | Re-run `-c` / `-f` query every `SEC` seconds (supports floats like `0.5`) |
| `-n`, `--count N` | Stop `--watch` after `N` refreshes |
| `-h`, `--help` | Concise CLI usage summary |
| `--help-full`, `--help-llm`, `--reference` | Complete 127-line reference (live catalog with columns, dialect, functions, gotchas, examples) |

### Piping & watch mode examples

```sh
# Structured JSON output for scripts or LLMs
sqlsh -F json -c "FROM processes ORDER BY rss_bytes DESC LIMIT 5 SELECT pid, comm, rss_bytes"

# Pipe shell output into stdin()
git log --oneline -n 50 | sqlsh -c "FROM stdin() WHERE line ~ 'sqlsh' LIMIT 10"

# Pipe a SQL script on stdin (when neither -c nor -f is given)
echo "FROM loadavg" | sqlsh -F csv

# Live terminal dashboard refreshing every 0.5s
sqlsh --watch 0.5 -c "FROM processes ORDER BY rss_bytes DESC LIMIT 12 SELECT pid, comm, human_bytes(rss_bytes) AS rss, bar(rss_bytes, max(rss_bytes) OVER (), 16) AS mem"

# Bounded watch (3 samples in CSV)
sqlsh --watch 0.5 --count 3 -F csv -c "FROM loadavg"
```

---

## 2. Interactive REPL & Tab autocomplete

Launching `sqlsh` on a terminal with no `-c` or `-f` enters the raw-mode REPL with history, multi-line editing, and context-aware Tab completion ([sqlsh_complete.lxl](../../cmd/sqlsh_complete.lxl)):

### Meta-commands

| Command | Action |
|---|---|
| `cd [DIR]` / `pwd` | Change or print current working directory |
| `!<cmd>` | Run a shell command via `/bin/sh` |
| `\tables` / `\dt` / `SHOW TABLES` | List all built-in virtual tables and functions |
| `\d <name>` / `DESCRIBE <name>` | Describe columns of a built-in table or session `LET` variable |
| `\vars` | List session `LET` variables with row/column counts |
| `\format <fmt>` / `\f <fmt>` | Switch output format (`unicode`, `aligned`, `csv`, `tsv`, `json`, `jsonl`, `unaligned`, `html`) |
| `\x` | Toggle expanded vertical display |
| `\timing` | Toggle execution timing |
| `\watch [SEC] <SQL>` | Re-run SQL repeatedly every `SEC` seconds (default `0.5s`) |
| `\tui` | Open full-screen TUI workbench (preserving session `LET` variables both ways) |
| `help` / `help full` / `?` | Show interactive help or full dialect/schema reference |
| `exit` / `quit` / `\q` | Exit `sqlsh` |

### Line editing & autocomplete

- **Tab completion:** completes table/TVF names after `FROM` / `JOIN` / `\d` (including `proc.*`, `fs.*`, `sys.*`, `sh.*`, `json.*`, CTEs, `LET` vars), column names inferred from referenced tables (including alias-qualified `p.<Tab>`), SQL keywords & functions, filesystem paths inside `'...'` and `cd `, and `\meta` commands.
- **Line editor:** `Left`/`Right`/`Home`/`End`, `Up`/`Down` history, `Ctrl+A`/`E`/`K`/`U`/`W`/`L`, `Ctrl+C` (clear current buffer), `Ctrl+D` (exit on empty line).

---

## 3. Full-screen TUI workbench (`--tui` / `\tui`)

Built with Lexell's Elm-architecture TUI framework (`tui`, `tui_tea`, `tui_textarea`, `tui_widgets`) in [sqlsh_tui.lxl](../../cmd/sqlsh_tui.lxl):

```sh
./lexell/cmd/out/sqlsh --tui
./lexell/cmd/out/sqlsh --tui -c "FROM processes ORDER BY rss_bytes DESC LIMIT 50"
```

### Three-pane workbench

![Full-screen sqlsh TUI showing Sources catalog sidebar, SQL editor, and Results grid with bar()](sqlsh-tui-workbench.png)

*Left:* toggleable **Sources** catalog (`proc.*`, `sys.*`, `fs.*`, `sh.*`, `json.*`, and session `LET` variables). *Top right:* multi-line **SQL** editor. *Bottom right:* scrollable, sortable, mouse-interactive **Results** grid.

### Floating Tab autocomplete

![Floating Tab autocomplete popup completing proc.* tables in the SQL editor](sqlsh-tui-autocomplete.png)

### Live row filtering, sorting & column resizing

![Live grid filtering (FILT:sqlsh) and ascending column sort indicator](sqlsh-tui-filter.png)

- **Mouse column resizing:** drag any column's `│` divider (in the header or anywhere down the data rows) left/right to resize (`3..160` chars, highlighted with a bold `┃` guide while dragging). Double-click a divider to auto-fit; custom widths persist across re-runs (`r`) and auto-refreshes (`A`).
- **Keyboard column resizing:** `[` shrinks and `]` widens the focused column by 2 chars; `=` auto-fits it.

### Cell & JSON inspector modal (`v` / `Enter`)

![Cell inspector modal pretty-printing a JSON object over a dimmed backdrop](sqlsh-tui-inspect.png)

Press `v` or `Enter` on any cell to inspect its full contents (JSON objects and arrays are automatically pretty-printed), scroll with `Up`/`Down`, copy with `c`, and close with `Esc`.

### Complete TUI keybindings

| Scope | Keys | Action |
|---|---|---|
| Global | `F2` / `Shift+Tab` | Cycle focus across `Sources` → `Editor` → `Grid` |
| Global | `Ctrl+B` | Toggle `Sources` sidebar |
| Global | `Ctrl+T` | Toggle 2s auto-refresh |
| Global | `F1` / `?` | Open wrapped, scrollable keybindings help modal (`Up`/`Down` scroll, `Esc`/`q` close) |
| Global | `Ctrl+Q` | Quit TUI (returns to REPL if opened via `\tui`, keeping `LET` vars) |
| Editor | `Enter` | Execute SQL query |
| Editor | `Shift+Enter` / `Ctrl+J` | Insert newline |
| Editor | `Tab` | Open / accept floating autocomplete popup |
| Editor | `Ctrl+R` / `Ctrl+C` | Recall query history / clear SQL buffer |
| Grid | `Arrows` / `hjkl` / `PgUp`/`PgDn` / `g`/`G` | Navigate cells and rows (or click/wheel with mouse) |
| Grid | `s` / `S` (or click header) | Sort focused column ascending / descending |
| Grid | `/` (`n` / `N`) | Search grid cells (next / previous match) |
| Grid | `f` | Live substring row filter (`Esc` clears) |
| Grid | Drag `│` / `[` `]` / double-click `│` / `=` | Resize column width / auto-fit column |
| Grid | `v` / `Enter` | Open Cell / JSON inspector modal |
| Grid | `c` | Copy focused cell to clipboard |
| Grid | `e` | Export visible rows to `.csv`, `.tsv`, `.json`, or `.jsonl` (supports `$VAR`/`~/`) |
| Grid | `r` / `A` | Re-run last query / toggle 2s auto-refresh |
| Grid | `i` / `Esc` | Jump back to SQL Editor |
| Sources | `Enter` / `o` | Insert `FROM <table>` into editor / run `FROM <table> LIMIT 100` immediately |

---

## 4. Streaming & performance semantics

- **Lazy streaming & early stop:** `fs.grep`, `fs.lines`, `fs.files`, `fs.tar`, `fs.tail`, `fs.watch` (`inotify`), `sh.stdin`, `sh.exec`, `sys.generate_series`, and `proc.watch*` pull rows lazily (auto-decompressing `.gz`/`.zst` streams on the fly). Queries without `GROUP BY`, `DISTINCT`, window functions, or `ORDER BY` stop pulling the instant `OFFSET + LIMIT` post-`WHERE` / post-`JOIN` rows are found — immediately terminating spawned `exec` children and closing kernel `inotify` descriptors.
- **Bounded Top-K sorting:** Un-grouped `ORDER BY ... LIMIT N` queries maintain a bounded size-`N` (`+ OFFSET`) heap over the stream rather than materializing and sorting all input rows.
- **`/proc` pushdown:** `WHERE pid = N` pushes down directly into `processes`, `open_files`, `proc.env`, and `watch_processes` so non-matching `/proc/<pid>` entries are skipped.
- **Materializing operators:** `GROUP BY`, `DISTINCT`, `UNION`/`INTERSECT`/`EXCEPT`, `MATCH_RECOGNIZE`, window functions, `LET`, and unbounded `ORDER BY` materialize their retained rows in memory.

---

## 5. Using `sqlsh` with LLMs & agents

`sqlsh` is built to be self-describing for tool-calling LLMs:

1. **One-shot reference flag:** `sqlsh --help-llm` (alias `--help-full`) outputs a 127-line spec containing the live catalog generated from `catalogMeta()`, exact column lists, dialect rules, gotchas, and examples.
2. **Structured output:** `-F json` (JSON array of row objects) and `-F jsonl` (one object per line) avoid table-parsing ambiguity.
3. **Bundled agent skill:** [.agents/skills/sqlsh/SKILL.md](../../../.agents/skills/sqlsh/SKILL.md) teaches coding agents how to discover, invoke, and query with `sqlsh` reliably.
