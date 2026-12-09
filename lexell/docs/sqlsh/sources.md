# Data sources: `/proc`, volatile watches, `inotify`, files, and shell

Every built-in table and table-valued function (TVF) is strictly **read-only**. Most tables can be queried either qualified (`proc.processes`, `fs.files`) or unqualified (`processes`, `files`).

> **Note:** Bare `env` resolves to `sys.env` (your shell's environment). Use `proc.env([pid])` to inspect another process's `/proc/<pid>/environ`.

---

## 1. Linux `/proc` tables

| Table / Function | Aliases | Columns | Notes |
|---|---|---|---|
| `proc.processes` | `processes`, `ps` | `pid, ppid, uid, user, state, threads, priority, nice, virt_bytes, rss_bytes, shr_bytes, utime, stime, comm, cmdline, is_kthread` | Running processes; pushes down `WHERE pid = N` |
| `proc.threads` | `threads` | `pid, tgid, ppid, uid, user, state, threads, priority, nice, virt_bytes, rss_bytes, shr_bytes, utime, stime, comm, cmdline, is_thread, is_kthread` | All processes and threads (`/proc/*/task`) |
| `proc.open_files([pid])` | `open_files`, `lsof` | `pid, fd, path, kind` | `/proc/<pid>/fd`; `kind` is `file`, `socket`, `pipe`, `device`, `anon_inode`, or `other`; pushes down `WHERE pid = N` |
| `proc.env([pid])` | *(qualified only)* | `pid, name, value` | `/proc/<pid>/environ`; pushes down `WHERE pid = N` |
| `proc.meminfo` | `meminfo` | `key, kb, bytes` | `/proc/meminfo` counters |
| `proc.cpu_stat` | `cpu_stat` | `cpu, user, nice, system, idle, iowait, irq, softirq, steal, guest` | Cumulative jiffy counters from `/proc/stat` |
| `proc.loadavg` | `loadavg` | `one, five, fifteen, running, entities` | `/proc/loadavg` |
| `proc.mounts` | `mounts` | `device, mountpoint, fstype, options, dump_freq, pass_no` | `/proc/mounts` |
| `proc.sockets` | `sockets`, `ss` | `proto, state, local_addr, local_port, remote_addr, remote_port, uid, inode, path` | `/proc/net/{tcp,tcp6,udp,udp6,unix}` |
| `proc.diskstats` | `diskstats`, `iostat` | `major, minor, device, reads_ok, reads_merged, read_sectors, read_ms, writes_ok, writes_merged, write_sectors, write_ms, io_in_progress, io_ms, weighted_io_ms` | Block device I/O stats (`/proc/diskstats`) |
| `proc.cpuinfo` | `cpuinfo`, `lscpu` | `processor, vendor_id, model_name, cpu_family, model, stepping, mhz, cache_kb, physical_id, core_id, cpu_cores, siblings, flags` | Per-CPU hardware metadata (`/proc/cpuinfo`) |
| `proc.sysctl([prefix])` | `sysctl` | `key, value` | Kernel sysctl tree under `/proc/sys/*` (optional dotted prefix like `'net.ipv4'`) |

```sql
-- Listening TCP/TCP6 ports
FROM sockets
WHERE state = 'LISTEN' AND proto LIKE 'tcp%'
ORDER BY local_port
SELECT proto, local_addr, local_port, uid, inode;

-- Memory summary in human-readable units
FROM meminfo
WHERE key IN ('MemTotal', 'MemFree', 'MemAvailable', 'Buffers', 'Cached')
SELECT key, human_bytes(bytes) AS size;
```

---

## 2. Volatile `/proc` time-series snapshot streams

Instead of a single point-in-time read, the `proc.watch*` functions sample `/proc` periodically every `interval_sec` seconds (supporting floats like `0.5`) and stream timestamped rows lazily through the query engine.

| Function | Aliases | Columns |
|---|---|---|
| `proc.watch(source [, interval_sec [, count]])` | `watch` | `sample_no, elapsed_ms, <source columns>` |
| `proc.watch_processes([interval_sec [, count]])` | `watch_processes`, `watch_ps` | `sample_no, elapsed_ms, <processes columns>` |
| `proc.watch_threads([interval_sec [, count]])` | `watch_threads` | `sample_no, elapsed_ms, <threads columns>` |
| `proc.watch_meminfo([interval_sec [, count]])` | `watch_meminfo` | `sample_no, elapsed_ms, key, kb, bytes` |
| `proc.watch_cpu_stat([interval_sec [, count]])` | `watch_cpu_stat` | `sample_no, elapsed_ms, cpu, user, nice, system, idle, iowait, irq, softirq, steal, guest` |
| `proc.watch_loadavg([interval_sec [, count]])` | `watch_loadavg` | `sample_no, elapsed_ms, one, five, fifteen, running, entities` |
| `proc.watch_sockets([interval_sec [, count]])` | `watch_sockets` | `sample_no, elapsed_ms, <sockets columns>` |
| `proc.watch_diskstats([interval_sec [, count]])` | `watch_diskstats` | `sample_no, elapsed_ms, <diskstats columns>` |

### Arguments & streaming behavior

- **`source`** (for `proc.watch`): `'processes'` (`'ps'`), `'threads'`, `'meminfo'`, `'cpu_stat'`, `'loadavg'`, `'sockets'` (`'ss'`), or `'diskstats'` (`'iostat'`).
- **`interval_sec`**: seconds between snapshots (int or float, default `0.5`). Snapshot `#1` is emitted immediately with `elapsed_ms = 0`; `sqlsh` sleeps *between* snapshots, never after the last one.
- **`count`**: number of snapshots to capture. When omitted (or `< 0`), the stream runs indefinitely until `LIMIT` stops pulling or `Ctrl+C` interrupts it.
- **Important:** When feeding a `watch_*` stream into a blocking operator (`GROUP BY`, `ORDER BY`, or `MATCH_RECOGNIZE`), always pass a finite `count`.

```sql
-- Lazy infinite stream: stops immediately after 3 loadavg samples (1s total)
FROM watch_loadavg(0.5)
LIMIT 3
SELECT sample_no, elapsed_ms, one, running;

-- Sample /proc every 0.5s for 10 snapshots and chart memory growth per process
FROM watch_processes(0.5, 10)
GROUP BY pid, comm
HAVING max(rss_bytes) > min(rss_bytes)
SELECT pid, comm,
       sparkline(rss_bytes) AS rss_trend,
       human_bytes(max(rss_bytes) - min(rss_bytes)) AS delta
ORDER BY max(rss_bytes) - min(rss_bytes) DESC;
```

---

## 3. Live Linux `inotify` filesystem event stream (`fs.watch`)

`fs.watch` (aliases **`inotify`**, **`watch_fs`**) opens a non-blocking Linux kernel `inotify` descriptor (`inotify_init1` + `inotify_add_watch` + `io.poll`) and streams decoded kernel `struct inotify_event` records as SQL rows.

### Syntax

```text
fs.watch( [ path [, duration_sec [, max_depth [, events ] ] ] ] )
inotify(  [ path [, duration_sec [, max_depth [, events ] ] ] ] )
watch_fs( [ path [, duration_sec [, max_depth [, events ] ] ] ] )
```

### Arguments

- **`path`**: directory or single file to watch (default `'.'`).
- **`duration_sec`**: optional float/int time window in seconds. Omit (or pass `-1`) to stream indefinitely until `LIMIT` stops pulling. Always pass a finite `duration_sec` when combining with `GROUP BY`, `ORDER BY`, or `MATCH_RECOGNIZE`.
- **`max_depth`**: subdirectory recursion depth (default `4`; `0` = non-recursive; `-1` = unlimited depth up to 4096 watches). Newly created or moved-in subdirectories within `max_depth` are automatically watched.
- **`events`**: optional comma-separated event filter:
  - Default (`''` or `'default'`): `create,delete,modify,attrib,close_write,move,delete_self,move_self` (excludes noisy `open`/`access`/`close_nowrite`).
  - `'all'`: enables all flags including `open`, `access`, `close_nowrite`, and `ignored`.
  - Individual names: `create`, `delete`, `modify`, `attrib`, `close_write`, `close_nowrite`, `close`, `open`, `access`, `moved_from`, `moved_to`, `move` (`rename`), `delete_self`, `move_self`, `ignored`.

### Columns

| Column | Type | Meaning |
|---|---|---|
| `seq` | `int` | 1-based event sequence number |
| `elapsed_ms` | `int` | Milliseconds since watch started |
| `ts` | `int` | Unix timestamp (seconds) |
| `event` | `text` | Primary event name (`CREATE`, `DELETE`, `MODIFY`, `CLOSE_WRITE`, `MOVED_FROM`, `MOVED_TO`, `ATTRIB`, `OPEN`, `ACCESS`, ...) |
| `events` | `text` | Full comma-separated kernel flags (e.g. `CREATE,ISDIR`, `MOVED_TO`) |
| `path` | `text` | Full path (`dir/name`, or watched path for self-events) |
| `dir` | `text` | Watched directory (or parent directory for a file watch) |
| `name` | `text` | Filename within `dir` |
| `is_dir` | `bool` | `true` when `IN_ISDIR` is set |
| `cookie` | `int` | Kernel rename correlation ID pairing `MOVED_FROM` and `MOVED_TO` (`0` otherwise) |
| `wd` | `int` | Kernel watch descriptor |
| `mask` | `int` | Raw kernel `u32` mask bitfield |

```sql
-- Stream the next 10 file creations lazily (closes inotify fd immediately on LIMIT)
FROM inotify('/tmp/work')
WHERE event = 'CREATE'
LIMIT 10
SELECT seq, elapsed_ms, path, is_dir;

-- Summarize 10 seconds of activity under the current directory
FROM inotify('.', 10)
GROUP BY event
SELECT event, count(*) AS hits
ORDER BY hits DESC;
```

See [Row pattern recognition (`MATCH_RECOGNIZE`)](match-recognize.md) for correlating atomic editor saves and renames via `cookie` on live `inotify` streams.

### Live log tailing (`fs.tail` / `tail`)

```sql
-- Follow newly appended lines via inotify and stop after 20 lines (supports log rotation & truncation)
FROM fs.tail('/var/log/syslog') LIMIT 20 SELECT line_no, elapsed_ms, line;

-- Tail for 10s starting from existing lines (`from_start = true`)
FROM tail('/tmp/app.log', 10, true) WHERE line LIKE '%ERROR%';
```

---

## 4. Filesystem & file content sources

| Table / Function | Aliases | Columns | Notes |
|---|---|---|---|
| `fs.ls([path])` | `ls` | `name, path, kind, size, mtime, mode, perm, uid, gid, ino, nlink, ext` | Non-recursive directory listing (default `'.'`) |
| `fs.files([root [, max_depth]])` | `files` | `name, path, dir, ext, kind, size, mtime, mode, perm, uid, gid, ino, nlink` | Lazy streaming recursive walk (default `'.'`, skips unreadable dirs) |
| `fs.df([path])` | `df` | `device, mountpoint, fstype, total_bytes, used_bytes, avail_bytes, pct_used, inodes_total, inodes_free` | Filesystem disk & inode usage (`statvfs`) |
| `fs.du([root [, max_depth]])` | `du` | `path, dir, depth, bytes, files, dirs` | Recursive directory disk usage summary (deduplicates hardlinks) |
| `fs.lines(path)` | `lines` | `path, line_no, line` | Lazy streaming line reader (64 KiB buffer; auto-decompresses `.gz` / `.zst`) |
| `fs.grep(path_or_glob, pattern)` | `grep` | `path, line_no, line` | Lazy streaming regex search over files, dirs, globs, `.gz`, and `.zst` |
| `fs.read_text(path)` | `read_text` | `path, size, content` | Whole file as a single row (auto-decompresses `.gz` / `.zst`) |
| `fs.read_csv(path [, delim])` | `read_csv` | *header columns* | CSV/TSV with header row (auto-selects tab for `.tsv`/`.tsv.gz`/`.tsv.zst`; cast numbers with `::int`/`::float`) |
| `fs.read_json(path)` | `read_json` | *inferred keys* | JSON object (1 row) or array of objects (N rows; supports `.gz` / `.zst`) |
| `fs.read_jsonl(path)` | `read_jsonl` | *inferred keys* | Newline-delimited JSON (supports `.gz` / `.zst`) |
| `fs.read_yaml(path)` | `read_yaml` | *inferred keys* | YAML file parsed into rows (single/multi-doc or sequence; supports `.gz` / `.zst`) |
| `fs.tar(path [, glob])` | `tar` | `path, kind, size, mtime, mode, perm, uid, gid, uname, gname, linkname` | Stream members of `.tar`, `.tar.gz`/`.tgz`, or `.tar.zst`/`.tzst` |
| `fs.tar_read(archive, member)` | `tar_read` | `archive, path, size, content` | Read a single member file from a `.tar`, `.tar.gz`, or `.tar.zst` archive |

> **Environment variable & tilde expansion:** All `fs.*` path arguments (as well as REPL `cd`, TUI export paths, and Tab path completion) automatically expand `$VAR`, `${VAR}`, `${VAR:-default}`, `\$` escapes, and leading `~/`:
> ```sql
> FROM fs.files('$HOME/Work', 2) WHERE ext = 'lxl' LIMIT 20;
> FROM read_csv('${DATA_DIR:-.}/metrics.csv') SELECT *;
> ```
> Unset variables without `:-default` stay literal so typos fail cleanly instead of silently reading `/`.

### CSV and TSV (`read_csv`)

```sql
-- Standard RFC 4180 CSV (cast numeric columns with ::int or ::float)
FROM read_csv('staff.csv')
WHERE salary::int >= 100000
ORDER BY salary::int DESC
SELECT name, dept, salary::int AS sal;

-- TSV auto-detected from .tsv extension, or pass an explicit 1-char delimiter
FROM read_csv('metrics.tsv') LIMIT 20;
FROM read_csv('export.psv', '|') LIMIT 20;

-- Compressed logs, YAML configs, and tar archives work directly in-process
FROM grep('/var/log/*.log.gz', 'ERROR') LIMIT 20 SELECT path, line_no, line;
FROM fs.tar('release.tar.gz', '*.md') ORDER BY size DESC SELECT path, human_bytes(size) AS sz;
FROM read_yaml('docker-compose.yml') SELECT services->>'web' AS web_cfg;
```

---

## 5. Network, system, series, shell & JSON sources

| Table / Function | Aliases | Columns | Notes |
|---|---|---|---|
| `net.interfaces` | `interfaces`, `ifconfig`, `ip_addr` | `iface, state, up, loopback, mac, mtu, ipv4, ipv6, rx_bytes, rx_packets, rx_errs, tx_bytes, tx_packets, tx_errs` | `getifaddrs(3)` + `/sys/class/net/*` + `/proc/net/dev` |
| `net.routes` | `routes`, `route` | `iface, destination, gateway, netmask, flags, metric, mtu` | IPv4 routes (`/proc/net/route`) |
| `net.arp` | `arp` | `ip, hw_type, flags, mac, mask, iface` | ARP cache (`/proc/net/arp`) |
| `sys.users` | `users` | `username, uid, gid, gecos, home, shell` | `/etc/passwd` |
| `sys.groups` | `groups` | `name, gid, members` | `/etc/group` |
| `sys.env` | `env` | `name, value` | Current shell environment variables |
| `sys.info` | `uname, uptime` | `sysname, hostname, release, version, machine, uptime_sec, idle_sec, cpus, uid, gid, user, pid, cwd` | Kernel `uname`, `/proc/uptime`, CPU count, and user/process identity |
| `sys.tables` | `tables` | `schema_name, table_name, kind, columns, description` | Built-in catalog |
| `sys.generate_series(start, stop [, step])` | `generate_series` | `value` | Lazy streaming integer generator (ascending or descending) |
| `sh.exec(cmd)` | `exec` | `line_no, line` | Lazy streaming stdout from `/bin/sh -c cmd` (kills child on `LIMIT` early exit) |
| `sh.stdin()` | `stdin` | `line_no, line` | Lazy streaming stdin when piped alongside `-c` / `-f` |
| `json.json_each(doc)` / `json_each_text(doc)` | `jsonb_each*` | `key, value` | Expand JSON object entries |
| `json.json_array_elements(doc)` / `..._text(doc)` | `jsonb_array_elements*` | `value` | Expand JSON array elements |
| `json.json_object_keys(doc)` | `jsonb_object_keys` | `key` | Keys of a JSON object |
| `json.jsonb_path_query(doc, path [, vars])` | `jsonb_path_query` | `value` | JSONPath rows (see [SQL/JSON](json.md)) |

```sql
-- Huge generate_series range finishes in <1ms thanks to lazy streaming
FROM generate_series(1, 1000000000) OFFSET 4 LIMIT 4
SELECT value, value * value AS sq;
```

```text
 value │ sq
───────┼────
     5 │ 25
     6 │ 36
     7 │ 49
     8 │ 64
(4 rows)
```
