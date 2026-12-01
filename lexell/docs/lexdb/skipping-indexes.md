# Data skipping indexes

Data skipping indexes let lexdb skip large chunks of a table during analytical scans without reading or scanning rows
that cannot possibly match your `WHERE` clause.

Unlike a traditional B+tree index — which stores an entry for every single row and must be updated on every write — a
data skipping index stores a tiny **summary per block of rows** (and rolls those summaries up the table's B+tree so
entire subtrees can be skipped in one check). That gives you three practical advantages:

- **Tiny footprint:** kilobytes instead of gigabytes, even on wide analytical tables.
- **Zero OLTP write slowdown:** `INSERT`, `UPDATE`, and `DELETE` never synchronously rebuild Bloom filters or summaries.
- **Accelerates queries B+trees cannot:** including leading-wildcard `LIKE '%google%'` substring searches and unsorted
  high-cardinality filters across wide tables.

Data skipping works identically across the PostgreSQL, Oracle (TNS), and SQL Server (TDS) doors and respects MVCC
snapshot isolation. Summaries are kept in memory: `CREATE INDEX` makes them, and after a restart the first scan of a
table makes them again.

## What you already get for free (automatic zone maps)

You do **not** need to create an index for basic numeric or date/time range filtering. Whenever lexdb checkpoints rows
into its columnar format, every integer, date, time, and timestamp column automatically tracks its minimum and maximum
values per block and rolls them up the B+tree.

With zero configuration, lexdb automatically skips non-matching subtrees and blocks for:

- Range and equality filters (`=`, `<`, `<=`, `>`, `>=`, `BETWEEN`) — e.g. `WHERE created_at >= '2026-11-01'` or
  `WHERE amount > 50000`
- Not-equal filters (`<>` / `!=`) when a whole block contains only the excluded value
- Membership lists (`IN (...)`) and `OR` chains of equalities
- Top-N queries (`ORDER BY score DESC LIMIT 10`) — as lexdb finds high values, it raises a live threshold and skips any
  remaining blocks whose maximum cannot make the top 10

## When to use a skipping index vs a regular B+tree index

| Situation | Use a regular B+tree `CREATE INDEX` | Use a skipping index |
|---|---|---|
| OLTP point lookups expecting sub-millisecond reads of 1–10 rows (`WHERE email = '...'`) | **Yes** — jumps straight to exact rows | No — skips blocks, still scans matching blocks |
| Enforcing `UNIQUE` constraints or avoiding sorts (`ORDER BY`) | **Yes** | No |
| Wide append-mostly / analytical tables where you filter on many different columns | Expensive (large indexes, slower writes) | **Yes** — tiny, zero write amplification |
| Substring or keyword search (`WHERE url LIKE '%google%'`) | Cannot use a normal B+tree | **Yes** (`ngrambf` or `tokenbf`) |
| Filtering by an unsorted ID or rare value in a 10M-row log table (`WHERE user_id = 42`) | Good if queried constantly; heavy otherwise | **Yes** (`bloom_filter`) |

## Quick guide: which skipping index should I pick?

| What your query looks like | Recommended index |
|---|---|
| `WHERE created_at BETWEEN ...` or `WHERE amount > 1000` (numeric/date) | **None needed** (automatic zone maps already handle it) |
| `WHERE code BETWEEN 'US-001' AND 'US-099'` (clustered/ordered **text**) | **`minmax`** (alias `brin`) |
| `WHERE status = 'failed'` or `WHERE country IN ('JP', 'KR')` (**few distinct values** per block, unsorted) | **`set`** |
| `WHERE user_id = 435090932899640449` or `WHERE trace_id = '...'` (**many distinct values**, exact `=` / `IN`) | **`bloom_filter`** (alias `bloom`) |
| `WHERE url LIKE '%google%'` or `WHERE title ILIKE '%error%'` (**any substring** match in text) | **`ngrambf`** |
| `WHERE has_token(log_msg, 'timeout')`, `WHERE log_msg ~ '\ytimeout\y'` or `WHERE log_msg LIKE '% timeout %'` (**whole-word / token** match in long text) | **`tokenbf`** (add `WITH (case_insensitive = true)` for `ILIKE`, `has_token_ci` and `~*`) |

Conditions joined by `OR` can use skipping indexes too, as long as every branch of the `OR` has a condition one of the
table's indexes (or the automatic zone maps) can check — see [OR conditions](#or-conditions).

## The five index types explained

### 1. `minmax` (alias `brin`) — ranges on clustered data

**What it stores:** Only the smallest and largest value in each block (and the combined min/max of each parent subtree).

**When it helps:**
- **Text columns with natural ordering or clustering**, such as ISO timestamp strings (`'2026-11-26T...'`), sequential
  invoice/order numbers (`'INV-000142'`), or data loaded grouped by region or tenant. Automatic zone maps cover numbers
  and dates, so `minmax` brings the same range and Top-N pruning to `text` / `varchar` / `nvarchar` columns.

**When it does not help:** Randomly shuffled values (like random UUIDs or hashed IDs). If every block contains values
spanning from `'000...'` to `'fff...'`, the min/max range covers everything and nothing can be skipped.

```sql
CREATE SKIPPING INDEX ix_logs_iso_ts ON app_logs (iso_timestamp) USING minmax;
-- Helps: WHERE iso_timestamp >= '2026-11-20' AND iso_timestamp < '2026-11-21'
-- Helps: ORDER BY iso_timestamp DESC LIMIT 50
```

### 2. `set` — low-cardinality columns (even when unsorted)

**What it stores:** The exact set of distinct values present in each block, up to `max_rows` (default `32`). If a block
has more than `max_rows` distinct values, that block is marked saturated and skipped checks conservatively fall back
to scanning it.

**When it helps:**
- **Status codes, event types, tenants, countries, device types, or categories** where each block only contains a
  handful of distinct values — especially when those values are **not** sorted or clustered cleanly enough for `minmax`.
  For example, if a block contains only `{'AU', 'GB', 'US'}`, `minmax` sees the range `'AU'..'US'` and cannot skip
  `WHERE country = 'JP'`, whereas `set` knows `'JP'` is absent and skips the entire block.
- Supports `=`, `<>`, `<`, `<=`, `>`, `>=`, `BETWEEN`, `IN (...)`, and case-sensitive `LIKE` (checking each distinct
  value in the set against the pattern).

**When it does not help:** High-cardinality columns (`user_id`, `url`, `email`) where every block has hundreds of
distinct values. Those blocks will immediately exceed `max_rows` and saturate.

```sql
CREATE SKIPPING INDEX ix_events_status ON events (status) USING set WITH (max_rows = 64);
-- Helps: WHERE status = 'refunded'
-- Helps: WHERE status IN ('failed', 'timeout')
```

### 3. `bloom_filter` (alias `bloom`) — needle-in-a-haystack equality lookups

**What it stores:** A fixed-size Bloom filter bitset per block (and bitwise-OR'd into parent subtrees). A Bloom filter
can guarantee "this value is **definitely not** in this block" (zero false negatives) with only a small chance of a
false positive (reading a block that didn't match).

**When it helps:**
- **Selective `=` or `IN (...)` lookups on high-cardinality, unsorted columns** — such as `user_id`, `session_id`,
  `customer_id`, `order_uuid`, `trace_id`, or `ip_address` in large event/clickstream tables.
- Whenever a single user or trace only appears in a small fraction of blocks across a large table, `bloom_filter` lets
  lexdb skip all the other blocks without paying the disk, memory, or insert cost of a full secondary B+tree index.

**When it does not help:**
- Range queries (`>`, `BETWEEN`) or substring `LIKE '%foo%'` — Bloom filters only test exact equality.
- Very common values that appear on almost every block (e.g., `WHERE is_bot = 0` or a power-user present in every
  block).

```sql
CREATE INDEX hits_uid_bf ON hits USING bloom_filter (userid);
-- Helps: WHERE userid = 435090932899640449
-- Helps: WHERE userid IN (101, 202, 303)
```

### 4. `ngrambf` (alias `ngrambf_v1`) — substring search (`LIKE '%...%'`)

**What it stores:** A Bloom filter containing every `n`-character sliding substring (default `n = 3`, trigrams) of the
text values in the block. For example, `'google'` inserts `'goo'`, `'oog'`, `'ogl'`, and `'gle'`. When you query
`WHERE url LIKE '%google%'`, lexdb checks whether all four trigrams exist in the block's Bloom filter; if any one is
missing, the block is skipped.

**When it helps:**
- **Arbitrary substring matching** (`LIKE '%google%'`, `LIKE '%err_503%'`, `LIKE '%@acme.com'`) in URLs, page titles,
  emails, user agents, or short identifiers — queries where a standard B+tree index cannot help at all because of the
  leading `%`.
- Works for exact `=`, `IN (...)`, and any `LIKE` pattern that has at least one literal segment of length `>= n`.
- Works for PostgreSQL's case-insensitive **`ILIKE`** with no extra setup: lexdb checks each n-gram of the pattern in
  every upper/lower-case spelling (`'goo'`, `'Goo'`, `'GOO'`, ...), so `WHERE title ILIKE '%google%'` skips blocks that
  contain no spelling of `google`. An n-gram with more than 6 letters is not checked this way; with `n` up to 6, every
  n-gram is. For fewer checks and fewer false positives on `ILIKE`-heavy columns, create the index
  `WITH (case_insensitive = true)` (see [Case-insensitive search](#case-insensitive-search-ilike)).
- Automatically handles SQL Server's case-insensitive `NVARCHAR` columns (`COLL_CI`) by folding ASCII case so pruning
  matches T-SQL's case-insensitive `LIKE` semantics.

**When it does not help:**
- Patterns whose literal pieces are shorter than `n` (e.g., `LIKE '%ok%'` cannot be pruned by a 3-gram index; use
  `n = 2` if you frequently search 2-character substrings, at the cost of faster filter saturation).
- Patterns containing `_` or an escape character (`LIKE '%err_503%'`): only patterns of literal text and `%` are
  pruned today. The query still returns the right rows; it just scans every block.
- Very common substrings that appear in nearly every block (e.g. `LIKE '%https://%'`).
- Very long prose/log bodies where a single block generates thousands of distinct trigrams and fills up the filter —
  for long multi-word text, prefer `tokenbf` below.

```sql
CREATE SKIPPING INDEX hits_url_ng ON hits (url) USING ngrambf(3, 2048, 3);
-- Helps: WHERE url LIKE '%google%'
-- Helps: WHERE url LIKE '%/checkout/%'
```

### 5. `tokenbf` (alias `tokenbf_v1`) — whole-word / keyword search in long text

**What it stores:** A Bloom filter of **whole alphanumeric tokens** split on non-alphanumeric separators (spaces,
punctuation, slashes, hyphens). For example, `'https://news.example.com/checkout/error-503'` indexes the tokens
`'https'`, `'news'`, `'example'`, `'com'`, `'checkout'`, `'error'`, and `'503'`.

**When it helps:**
- **Whole-word or keyword filtering on verbose text columns** such as application logs, stack traces, descriptions,
  search queries, or long URLs.
- Because a block of long text has far fewer distinct whole words than 3-character n-grams, `tokenbf` stays sparse and
  keeps skipping blocks even on columns where `ngrambf` would saturate.

**When it does not help:**
- **Unbounded or mid-word substring matches:** `WHERE msg LIKE '%timeout%'` (with `%` directly touching the word) will
  *not* prune blocks with `tokenbf` because `%` could match part of a longer word like `'mytimeout'`. Include
  non-alphanumeric separators around the token — such as `LIKE '% timeout %'`, `LIKE '%/checkout/%'`, or
  `LIKE '%.google.%'` — or, better, ask for the whole word: `has_token(msg, 'timeout')` or `msg ~ '\ytimeout\y'`
  (see [Whole-word search](#whole-word-search-has_token-and-regular-expressions)). Use `ngrambf` when you need
  arbitrary `%substring%` matching.
- **`ILIKE` on an index of the text as written:** a word could be stored as `Timeout`, `TIMEOUT` or `timeout`, so only
  tokens with no letters (`'% 503 %'`) are checked. Create the index `WITH (case_insensitive = true)` to prune `ILIKE`
  on words.

```sql
CREATE SKIPPING INDEX ix_logs_msg_tok ON app_logs (message) USING tokenbf(2048, 3);
-- Helps: WHERE message LIKE '% timeout %'
-- Helps: WHERE message LIKE '%/checkout/%'
-- Helps: WHERE message LIKE '%.google.%'
```

## Case-insensitive search (`ILIKE`)

PostgreSQL's `ILIKE` can skip blocks in two ways (`NOT ILIKE`, like `NOT LIKE`, is not pruned):

| Index | What `ILIKE` gets |
|---|---|
| `ngrambf` on the text as written (the default) | Pruned: each n-gram is checked in all its upper/lower-case spellings. |
| `tokenbf` on the text as written (the default) | Only tokens made of digits are checked. |
| `ngrambf` or `tokenbf` `WITH (case_insensitive = true)` | Pruned directly: the index stores the text with ASCII letters folded to lower case. |

A `case_insensitive` index still prunes ordinary case-sensitive `LIKE`: the pattern is folded the same way before the
check, so it skips the blocks where no spelling of the pattern can occur (a little less selective than a
case-sensitive index when the same letters occur in another case).

lexdb's `ILIKE` folds ASCII letters only (`A`–`Z`), and so does the index; letters outside ASCII must match exactly,
as in the query itself.

```sql
CREATE SKIPPING INDEX ix_logs_msg_tok ON app_logs (message) USING tokenbf WITH (case_insensitive = true);
-- Helps: WHERE message ILIKE '% timeout %'
-- Helps: WHERE message LIKE '% Timeout %'

CREATE SKIPPING INDEX ix_pages_title_ng ON pages (title) USING ngrambf(3, 4096, 3);
-- Helps: WHERE title ILIKE '%google%'   (no option needed for ngrambf)
```

## Whole-word search (`has_token` and regular expressions)

`LIKE` cannot say "this word, whole": `'%timeout%'` also matches `mytimeout`, so `tokenbf` cannot use it. Two ways to
ask for a whole word let `tokenbf` skip blocks:

**`has_token(text, word)`** (lexdb's, in all three doors; also spelled `hasToken` as in ClickHouse) is true when
*word* is one of the text's tokens, split exactly as `tokenbf` splits them: runs of ASCII letters and digits, with
everything else (spaces, punctuation, `_`, characters outside ASCII) between. `has_token_ci` (`hasTokenCaseInsensitive`)
ignores the case of ASCII letters. *word* must be a single token (`22023` otherwise); NULL in, NULL out.

```sql
SELECT has_token('ERROR checkout_timeout on node-7', 'timeout');   -- true: _ separates tokens
SELECT has_token('mycheckout ok', 'checkout');                     -- false: not a whole token
SELECT count(*) FROM app_logs WHERE has_token(message, 'timeout');
SELECT count(*) FROM app_logs WHERE has_token_ci(message, 'Timeout');
```

**Regular expressions with word boundaries** — PostgreSQL's `~`, `~*` and `regexp_like`, SQL Server's and Oracle's
`REGEXP_LIKE` — are pruned when the pattern is a constant. lexdb reads the literal text the pattern requires in every
match, and a run next to a word boundary (`\y`, `\m`, `\M`, `\b`) or an anchor (`^`, `$`) gives whole tokens to check:

```sql
SELECT count(*) FROM app_logs WHERE message ~ '\ytimeout\y';            -- tokenbf checks "timeout"
SELECT count(*) FROM app_logs WHERE message ~ '^GET /api/v[0-9]';        -- checks "GET" and "api"
SELECT count(*) FROM app_logs WHERE regexp_like(message, '\yerror 503\y');
```

A literal run that is not next to a boundary still lets `ngrambf` skip blocks (`message ~ 'google'`). What is not
read: alternation (`a|b`), embedded options (`(?i)`), back references and other escapes lexdb does not know, the `x`
(expanded) flag; text inside a group or a bracket, or before `*`, `?` or `{...}`, is not taken as required. Those
patterns still give the right rows; they just scan every block.

How case affects these:

| Condition | `tokenbf` as written | `tokenbf` `WITH (case_insensitive = true)` | `ngrambf` |
|---|---|---|---|
| `has_token`, `~`, `regexp_like` | every token | every token (folded to check) | every n-gram |
| `has_token_ci` | tokens of digits | every token | every n-gram, in all spellings |
| `~*`, `regexp_like(..., 'i')` | tokens of digits | tokens without `k` or `s` | n-grams without `k` or `s`, in all spellings |

A case-insensitive regular expression folds every Unicode letter: `k` also matches the Kelvin sign (`K`) and `s` the
long s (`ſ`), which are not part of any token, so words with those letters cannot be checked.

## OR conditions

A block is skipped for `WHERE a OR b` when the indexes prove that **neither** branch can match any row in it. Each
branch can use a different column and a different index, and a branch can itself be a group of `AND`ed conditions:

```sql
-- ngrambf on title, tokenbf on url: a block is skipped only if it can match neither
SELECT count(*) FROM pages WHERE title ILIKE '%release notes%' OR url LIKE '%/changelog/%';

-- one branch with two conditions: skipped when (title cannot match OR id is out of range) and url cannot match
SELECT count(*) FROM pages WHERE (title LIKE '%Release%' AND id > 9000) OR url ILIKE '%.google.%';
```

If one branch has no condition an index can check (for example `OR length(title) = 23`), the whole `OR` cannot skip
anything; other `AND`ed conditions in the same `WHERE` still can. An `OR` of `=` on one column is checked as an `IN`
list, as before.

## Hash-join runtime filters

Data skipping does not stop at literal `WHERE` predicates. When lexdb executes a hash join (including multi-way star
joins and semi-joins across all three doors), it summarizes the live build-side keys and pushes **runtime filters**
directly into the probe table's scan:

- **Min/Max bounds (always on, zero configuration):** Integer, date/time, composite-key, and text `[min, max]` bounds
  prune non-matching B+tree subtrees and `T_CLEAF` blocks through automatic zone maps and `minmax` skipping indexes. An
  empty build side (`0` matching rows) prunes 100% of probe leaves immediately.
- **Exact small sets (`<= 64` live keys):** Pushed as `=` / `IN (...)` predicates into `bloom_filter`, `set`, and
  `minmax` skipping indexes as well as columnar leaf kernels.
- **L1-hot register-blocked Bloom filters (`<= 32,768` sparse integer keys):** A compact 64-bit register-blocked Bloom
  filter (12 bits/key, capped at 64 KiB) prunes both `set` skipping index blocks (exact block-set intersection against
  the Bloom filter) and individual compressed columnar runs before non-key columns are decoded.
- **Zero overhead on unfiltered full-table joins:** When a probe table has no explicit skipping indexes and a runtime
  filter skips nothing across the first several batches, the scan automatically bypasses `SkipStore` lookups and runs
  lock-free.

## Measured impact

On the ClickBench 1M benchmark ([LexDB performance report](performance.md#clickbench-1m-rows)), adding three skipping
indexes on the 105-column `hits` table (`bloom_filter` on `UserID`, `ngrambf(3, 2048, 3)` on `URL` and `Title`)
accelerates selective point and substring-`LIKE` queries with exact output parity and zero OLTP write regression:

| Query | Filter pattern | Skipping index used | Baseline | With skipping index | Speedup |
|---|---|---|---:|---:|---:|
| `q19` | `WHERE UserID = 435090932899640449` | `bloom_filter(UserID)` | 173.2 ms | **42.6 ms** | **4.07×** |
| `q21` | `WHERE URL LIKE '%google%'` | `ngrambf(URL)` | 339.9 ms | **167.7 ms** | **2.03×** |
| `q23` | `WHERE Title LIKE '%Google%'` | `ngrambf(Title)` | 331.7 ms | **168.7 ms** | **1.97×** |
| `q22` | `WHERE Title LIKE '%Google%' AND URL NOT LIKE '%.google.%'` | `ngrambf(Title)` | 620.1 ms | **485.4 ms** | **1.28×** |

On the same table with all three skipping indexes present, 1,000 OLTP inserts ran in 303.9 ms vs 304.6 ms without them,
and 1,000 primary-key lookups ran in 44.4 ms vs 45.1 ms.

On a 1,000,000-row star-schema join benchmark ([full comparison against PostgreSQL 18](performance.md#selective-star-schema-joins-hash-join-runtime-filters-1m-fact-rows)),
hash-join runtime filters speed up selective joins by **1.24×–71.7×** (`4.87×` geometric mean) with zero configuration
on clustered numeric keys (`3.11×` via automatic zone maps, `13.7×` on empty builds) and up to **71.7×** when combined
with explicit `minmax`, `set`, and `bloom_filter` skipping indexes (**7.68×** faster than 1-core PostgreSQL 18 and
**4.46×** faster than 4-process PostgreSQL 18).

## JSON documents

A skipping index can summarise JSON documents in two ways (PostgreSQL door):

- **A path's text:** `CREATE INDEX ... USING bloom_filter ((data ->> 'did'))`, or a nested path
  (`(data -> 'commit' ->> 'text')`), with any of the five methods. A condition on the same path uses it: `=`, `<>`, `<`,
  `<=`, `>`, `>=` with a text constant, `LIKE` and `ILIKE` (`ngrambf`, `tokenbf`), and `has_token`.
- **The whole column:** `bloom_filter`, `ngrambf` or `tokenbf` on a `json` or `jsonb` column itself summarise every
  value in its documents, so one index serves a condition on **any** path: `data ->> 'kind' = 'x'`,
  `data -> 'a' ->> 'b' LIKE '%word%'`, `has_token(data ->> 'note', 'word')`, and `data @> '{"k": "v"}'` (each value of
  the right side). An equality with an object's or an array's text is not skipped by it. `minmax` and `set` on a whole
  JSON column are refused: index a path's text instead.

<!--setup: postgresql
CREATE TABLE events (id bigint PRIMARY KEY, data jsonb);
INSERT INTO events SELECT g, jsonb_build_object('did', 'did:' || g, 'kind', CASE WHEN g % 3 = 0 THEN 'commit' ELSE 'identity' END, 'commit', jsonb_build_object('text', 'post ' || g || ' word' || (g % 997))) FROM generate_series(1, 20000) g;
-->

<!-- example: postgresql -->
```sql
CREATE INDEX events_did ON events USING bloom_filter ((data ->> 'did'));
CREATE INDEX events_docs ON events USING bloom_filter (data);
SELECT id, data ->> 'kind' AS kind FROM events WHERE data ->> 'did' = 'did:12345';
SELECT count(*) FROM events WHERE data @> '{"did": "did:777"}';
```

```text
CREATE INDEX
CREATE INDEX
  id   |  kind  
-------+--------
 12345 | commit
(1 row)

 count 
-------
     1
(1 row)

```

A summary of a path or of a whole document is made from each document's text when a block is summarised, so documents
stored as long values outside their block (larger than a page) leave that block's summary unknown, and it is not
skipped.

## Syntax across doors

All three doors accept both `CREATE INDEX ... USING <method>` and `CREATE SKIPPING INDEX ... USING <method>`, as well
as `DROP [SKIPPING] INDEX`:

- **PostgreSQL** ([CREATE INDEX](sql/postgresql/create-index.md), [DROP INDEX](sql/postgresql/drop-index.md)):
  ```sql
  CREATE INDEX hits_uid_bf ON hits USING bloom_filter (userid);
  CREATE SKIPPING INDEX hits_url_ng ON hits (url) USING ngrambf(3, 2048, 3);
  CREATE SKIPPING INDEX hits_status_set ON hits (status) USING set WITH (max_rows = 64);
  DROP SKIPPING INDEX IF EXISTS hits_url_ng;
  ```
- **Oracle (TNS)** ([CREATE INDEX](sql/oracle/create-index.md), [DROP INDEX](sql/oracle/drop-index.md)):
  ```sql
  CREATE SKIPPING INDEX ix_events_uid_bf ON events (user_id) USING bloom_filter;
  CREATE SKIPPING INDEX ix_events_url_ng ON events (url) USING ngrambf(3, 2048, 3);
  DROP SKIPPING INDEX ix_events_url_ng;
  ```
- **SQL Server (TDS)** ([CREATE INDEX](sql/tsql/create-index.md), [DROP INDEX](sql/tsql/drop-index.md)):
  ```sql
  CREATE SKIPPING INDEX ix_events_url_ng ON dbo.events (url) USING ngrambf(3, 2048, 3);
  DROP SKIPPING INDEX IF EXISTS ix_events_url_ng ON dbo.events;
  ```

Constraints:

- Skipping indexes index a single column, or the text `->>` gives of a `json` or `jsonb` column's path (see
  [JSON documents](#json-documents)); no other expression, no multi-column keys, no `UNIQUE`.
- `ngrambf` and `tokenbf` require a text column (`0A000` otherwise).

## Parameter reference

| Method (aliases) | Positional parameters & defaults | `WITH (...)` options | Valid bounds | Supported types | Predicates pruned |
|---|---|---|---|---|---|
| `minmax` (`brin`) | none | none | — | integer, date, time, timestamp, `text`/`varchar`/`nvarchar` | `=`, `<>`, `<`, `<=`, `>`, `>=`, `BETWEEN`, `IN`, dynamic Top-N |
| `set` | `(max_rows)` — default `32` | `max_rows` | `1..4096` | integer, date, time, timestamp, `text`/`varchar`/`nvarchar` | `=`, `<>`, `<`, `<=`, `>`, `>=`, `BETWEEN`, `IN`, `LIKE` (case-sensitive text) |
| `bloom_filter` (`bloom`) | `(bits_per_key, size_bytes, hashes)` — default `(10, 2048, 3)` | `bits_per_key`, `size` / `size_bytes`, `hashes` | `size`: `64..65536`, `hashes`: `1..8` | integer, date, time, timestamp, `text`/`varchar`/`nvarchar` | `=`, `IN`, `OR` of equalities |
| `ngrambf` (`ngrambf_v1`) | `(n, size_bytes, hashes)` — default `(3, 2048, 3)` | `n` / `ngram`, `size` / `size_bytes`, `hashes`, `case_insensitive` | `n`: `2..8`, `size`: `128..65536`, `hashes`: `1..8` | `text`/`varchar`/`nvarchar` | `=`, `IN`, `LIKE`, `ILIKE` (any literal piece of length `>= n`; case-insensitive on `COLL_CI` or `case_insensitive`), `has_token`, `~` / `regexp_like` (their literal runs) |
| `tokenbf` (`tokenbf_v1`) | `(size_bytes, hashes)` — default `(2048, 3)` | `size` / `size_bytes`, `hashes`, `case_insensitive` | `size`: `128..65536`, `hashes`: `1..8` | `text`/`varchar`/`nvarchar` | `=`, `IN`, `LIKE` (complete alphanumeric tokens; case-insensitive on `COLL_CI` or `case_insensitive`), `ILIKE` (tokens of digits; every token with `case_insensitive`), `has_token` / `has_token_ci`, `~` / `~*` / `regexp_like` (whole tokens next to a word boundary) |

All of these predicates are also pruned inside an `OR` when every branch has one (see [OR conditions](#or-conditions)).

`case_insensitive` takes `true` / `false` (or `on` / `off`, `1` / `0`), defaults to `false`, and is accepted for
`ngrambf` and `tokenbf` only (`22023` otherwise).

**Tuning tip:** If a Bloom, n-gram, or token filter on a wide/verbose column is saturating (skipping few blocks),
increase `size_bytes` (for example from `2048` to `8192` or `16384`). For `set`, raise `max_rows` if a low-cardinality
column has slightly more than 32 distinct values per block (for example `max_rows = 128` for country codes).

## How writes, MVCC, and restarts work

- **Hierarchical rollup and saturation:** Leaf summaries roll up into parent B+tree nodes (union of min/max bounds,
  union of `set` values up to `max_rows`, bitwise OR of Bloom/n-gram/token bitsets). If a parent node saturates, lexdb
  never skips at that parent — guaranteeing zero false negatives — while still pruning child subtrees beneath it.
- **Zero OLTP write amplification:** `INSERT`, `UPDATE`, and `DELETE` never update Bloom filters or summaries inline.
  Mutating a block simply bumps an integer version counter up its ancestor path ($O(\text{tree height})$). Stale
  summaries are ignored immediately and refreshed lazily on the next scan or eagerly on `ANALYZE`.
- **MVCC safety:** Each B+tree node tracks the commit sequence of the last mutation in its subtree, so `REPEATABLE READ`
  and `SERIALIZABLE` snapshots only consult summaries that are guaranteed consistent with the reader's snapshot.
- **Restarts and lifecycle:** summaries are kept in memory, made by `CREATE [SKIPPING] INDEX` and by scans as they
  read a table's blocks. After a restart the first scan of a table reads its blocks and makes their summaries; the
  scans after it skip. (Summaries are not kept on disk: a page's number is given to other data once the page is freed,
  so a summary kept by page number could describe rows that are no longer there.) `TRUNCATE TABLE` clears summaries,
  `DROP TABLE` drops them, and `CREATE`/`DROP` skipping indexes are fully transactional (`ROLLBACK` restores the
  previous state).
