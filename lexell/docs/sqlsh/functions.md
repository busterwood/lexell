# Scalar and aggregate functions reference

All function names are case-insensitive. Unless noted otherwise, single-argument scalar functions propagate `NULL` (`fn(NULL) = NULL`).

---

## 1. Aggregate functions

Every aggregate works in `GROUP BY`, inside `OVER (...)` window frames, and inside `MATCH_RECOGNIZE` `MEASURES` / `DEFINE`, and supports `FILTER (WHERE cond)`.

| Function | Arguments | Description |
|---|---|---|
| `count(*)` | `*` | Row count (includes `NULL`s) |
| `count([DISTINCT] x)` | 1 | Count of non-`NULL` (or distinct non-`NULL`) values |
| `sum(x)` | 1 | Sum (preserves `int` if all inputs are `int`, otherwise `float`) |
| `avg(x)` | 1 | Arithmetic mean (`float`) |
| `min(x)` / `max(x)` | 1 | Minimum / maximum non-`NULL` value |
| `median(x)` | 1 | Exact 50th percentile via linear interpolation |
| `percentile_cont(x, p)` | 2 | Continuous percentile for $p \in [0.0, 1.0]$ |
| `stddev(x)` / `stddev_samp(x)` | 1 | Sample standard deviation (`NULL` when $n < 2$) |
| `stddev_pop(x)` | 1 | Population standard deviation |
| `variance(x)` / `var_samp(x)` | 1 | Sample variance (`NULL` when $n < 2$) |
| `var_pop(x)` | 1 | Population variance |
| `sparkline(x)` | 1 | Unicode 8-level sparkline (`▁▂▃▄▅▆▇█`) over non-`NULL` numeric values in order |
| `string_agg(x [, sep])` / `group_concat(x [, sep])` | 1–2 | Concatenate non-`NULL` text values with separator (default `','`) |
| `json_agg(x)` / `jsonb_agg(x)` | 1 | Aggregate values into a JSON array |
| `json_object_agg(k, v)` / `jsonb_object_agg(k, v)` | 2 | Aggregate key/value pairs into a JSON object |
| `GROUPING(c1 [, c2...])` | 1+ | Grouping bitmask for `ROLLUP` / `CUBE` / `GROUPING SETS` |

---

## 2. Visual, size, path, and time helpers

| Function | Description | Example |
|---|---|---|
| `bar(val, max [, width])` | Proportional Unicode eighth-block bar (`▏▎▍▌▋▊▉█`; default `width = 20`, clamped `1..200`) | `bar(rss_bytes, max(rss_bytes) OVER (), 16)` |
| `kb(n)` / `mb(n)` / `gb(n)` | Convert KiB / MiB / GiB to bytes (`n * 1024^k`) | `WHERE rss_bytes > mb(100)` |
| `human_bytes(n)` | Format byte count as `B`, `KiB`, `MiB`, `GiB`, `TiB` | `human_bytes(size)` → `'1.9 MiB'` |
| `basename(path)` | Final path component | `basename('/var/log/syslog')` → `'syslog'` |
| `dirname(path)` | Parent directory of path | `dirname('/var/log/syslog')` → `'/var/log'` |
| `ext(path)` | File extension without dot | `ext('sqlsh.lxl')` → `'lxl'` |
| `readlink(path)` | Symlink target (`NULL` if not a symlink) | `readlink('/bin/sh')` |
| `realpath(path)` | Canonicalized absolute path resolving symlinks | `realpath('~/Work')` |
| `getenv(name)` / `env(name)` | Look up environment variable (`NULL` if unset) | `getenv('HOME')` → `'/home/chris'` |
| `expand_env(s)` | Expand `$VAR`, `${VAR}`, `${VAR:-default}`, and `\$` | `expand_env('$HOME/Work')` |
| `expand_path(s)` | Expand env vars plus leading `~` / `~/` | `expand_path('~/Work')` |
| `hostname()` / `uname([part])` | Kernel host name or `uname` string/field (`s,n,r,v,m`) | `uname('release')` |
| `uptime()` / `uid()` / `gid()` / `username()` / `pwd()` | System uptime seconds, user/group ID, login name, and working dir | `uptime()` |
| `now()` | Current Unix timestamp in seconds (`int`) | `now() - mtime` |
| `strftime(epoch [, fmt])` | Format Unix epoch seconds (default `'%Y-%m-%d %H:%M:%S'`, UTC) | `strftime(mtime, '%Y-%m-%d')` |

---

## 2b. Hashing and encoding functions

| Function | Description | Example |
|---|---|---|
| `md5(s)` / `sha1(s)` / `sha256(s)` / `sha512(s)` | Lowercase hex digest of text | `sha256('abc')` |
| `crc32c(s)` / `crc32(s)` | CRC-32C checksum integer | `crc32c('abc')` |
| `file_md5(p)` / `file_sha1(p)` / `file_sha256(p)` / `file_sha512(p)` | Streaming 64 KiB file checksum (supports `$VAR`/`~/`) | `file_sha256(path)` |
| `base64_encode(s)` / `base64_decode(s)` | Base64 encode / decode | `base64_encode('hello')` |
| `hex(x)` / `unhex(h)` | Lowercase hex encode (int or bytes) / decode | `hex(255)` → `'ff'` |

---

## 3. String and regex functions

| Function | Description |
|---|---|
| `lower(s)` / `upper(s)` | ASCII lowercase / uppercase |
| `trim(s)` / `ltrim(s)` / `rtrim(s)` | Strip whitespace |
| `length(s)` / `char_length(s)` | Unicode rune count |
| `octet_length(s)` | UTF-8 byte length |
| `substr(s, start [, len])` / `substring(...)` | 1-based substring |
| `replace(s, old, new)` | Replace all occurrences of `old` with `new` |
| `split_part(s, delim, idx)` | 1-based field after splitting by `delim` |
| `concat(a, b, ...)` | Concatenate non-`NULL` arguments as text |
| `contains(s, sub)` / `starts_with(s, pre)` / `ends_with(s, suf)` | Boolean substring checks |
| `regexp_extract(s, pattern [, group])` | First regex match or capture group `group` (`0` = full match; `NULL` if no match) |
| `regexp_replace(s, pattern, repl)` | Replace regex matches with `repl` |

---

## 4. Math, null handling, and type conversions

| Function | Description |
|---|---|
| `abs(x)` | Absolute value (`int` or `float`) |
| `floor(x)` / `ceil(x)` | Floor / ceiling |
| `round(x [, digits])` | Round to nearest integer or `digits` decimal places |
| `coalesce(a, b, ...)` / `ifnull(a, b)` | First non-`NULL` argument |
| `nullif(a, b)` | Returns `NULL` if `a = b`, else `a` |
| `iif(cond, then_val, else_val)` | Inline conditional |
| `typeof(x)` | Runtime type name (`'null'`, `'int'`, `'float'`, `'bool'`, `'text'`) |
| `to_int(x)` / `to_float(x)` / `to_str(x)` | Explicit conversions (also `CAST(x AS type)` and `x::type`) |
| `from_yaml(s)` / `yaml_to_json(s)` | Convert YAML text into JSON text usable with `->` / `->>` / `JSON_VALUE` |

---

## 5. Window-only & `MATCH_RECOGNIZE` functions

- **Window-only:** `row_number()`, `rank()`, `dense_rank()`, `percent_rank()`, `cume_dist()`, `ntile(n)`, `lag(x[, n[, def]])`, `lead(x[, n[, def]])`, `first_value(x)`, `last_value(x)`, `nth_value(x, n)` — see [Windows & analytics](analytics.md).
- **`MATCH_RECOGNIZE`-only:** `PREV(x[, n[, def]])`, `NEXT(x[, n[, def]])`, `FIRST(x[, n])`, `LAST(x[, n])`, `CLASSIFIER([v])`, `MATCH_NUMBER()` — see [`MATCH_RECOGNIZE`](match-recognize.md).
- **SQL/JSON functions:** see [SQL/JSON reference](json.md).
