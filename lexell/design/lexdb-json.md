# lexdb's JSON operators: speed (JSONBench)

Status: stages 1, 2b and 4, and steps 5a, 5c, 5d, 5f and part of 5e of section 4 built (2026-11-30, single core): JSONBench 1M sums 0.85 s against PostgreSQL's 2.17 s on one core and 1.90 s with 4 processes, every query ahead; 10M 9.47 s against 23.4 s and 16.2 s (section 5). 5b, the rest of 5e and 5g (parallel) are not built.

## 1. Where it started

JSONBench 1M (`bench/jsonbench`, design/lexdb-benchmarks.md) on main `6f78d5eb`:
- **Totals:** lexdb summed 69.8 s over the five queries, against PostgreSQL 18's 1.9 s with 4 processes and 2.1 s on one core. Per query that is 16-116x.
- **Cause:** a `jsonb` value is kept as its canonical text (`formatJsonb`: keys in jsonb's order, `", "` and `": "`). Every `->`, `->>`, `#>`, `#>>`:
  1. parsed the whole document into a tree (`json.parse`), then checked it for `\u0000` (`hasNul`);
  2. took the member;
  3. wrote that member out again as text (`formatJsonb`, or compact for `json`).
- **The chains:** in `data->'commit'->>'collection'`, the middle step wrote `commit`'s whole object out, and the next operator parsed it again. Q4 makes five such calls a row.

## 2. Stage 1 (built)

- **In place** (`lexdb_json.arrow`, `arrowPath`, `extractPathKeys`). The member or element is found by scanning the text, without building it:
  - `valueEnd` skips a value: strings from quote to quote by `memchr` (`strEnd`), brackets by depth;
  - `fieldSpan` and `itemSpan` find a member or an element.
  - **Results:** `->` gives the member's text as it is in the value. Under `jsonb` that is canonical text already: `formatJsonb` writes each value alike wherever it is. Under `json` it is the text as written, which is what PostgreSQL gives. `->>` unescapes a string (no copy when it has no backslash), gives NULL for `null`, and gives an object's or array's text.
  - **Duplicate keys:** for a key given twice (`json` only), the last, as PostgreSQL's.
  - **Fallback:** a text the scan does not follow goes to the parser, which reports the error.
  - **The document:** read where it is, not copied.
- **jsonb's order:** the keys of a `jsonb` object are unique and sorted (length, then bytes), so the scan stops at the key, or where it would be.
  - The binder now also gives `->>` on `jsonb` its own call (`#jsonb_arrow_text`), so the scanner knows it may stop early.
- **Chains in one walk:** `x -> a -> b ... [->> z]` on `jsonb` is bound as one call (`#jsonb_path`, `#jsonb_path_text`). It walks the keys in one pass, each key as `->` takes it (a number an array's element, a text an object's member), with no copy of the steps.
  - `lexdb_sql.jsonbOp` makes these calls. A stored index expression is read back through the same function (`jsonbNorm`, from the column types), so a query's condition still matches an expression index. Before, only `data ->> 'kind'` matched `idx_bluesky`; now all of its first three columns do.
- **Old indexes:** the values of an index on `col -> 'k'` (an object's text) changed from compact to canonical text. A store made before is rewritten once at its first start: the tables with an index on an expression with these operators, as `ciUpgrade` does for the case-insensitive keys, under the mark `\x02jsonidx2`.
- **Checks:**
  - `tests/lexdb/run/exec_jsonops.lxl`, generated from PostgreSQL 18.6 (26 queries): whitespace, duplicate keys, escapes, negative indexes, NULL keys, scalars, chains, and the expression index used;
  - `exec_json`, `tds_json`, `tns_json`; the lexdb suite 456/456.
  - Two differences found that are older than this work are in KNOWN-ISSUES: `'1e3'::jsonb` stays `1e3`, and `'5'::jsonb -> 0` is NULL.

**Result (boost off, warm median of 3), against `6f78d5eb`:**

| query | before | stage 1 | PG 1 core | PG 4 processes |
|---|---:|---:|---:|---:|
| Q1 | 5,903.5 | 993.6 | 363.4 | 106.1 |
| Q2 | 15,618.2 | 2,611.4 | 791.8 | 785.5 |
| Q3 | 18,655.8 | 3,247.6 | 721.7 | 724.5 |
| Q4 | 14,425.4 | 2,453.6 | 124.2 | 124.7 |
| Q5 | 15,246.0 | 2,788.0 | 144.3 | 145.2 |
| total, ms | 69,848.9 | 12,094.2 | 2,145.4 | 1,886.0 |

**Tried and dropped:** scanning a string's first 32 bytes a byte at a time before `memchr`. It doubled the time, because Bluesky's identifiers and URIs are about 60 bytes, so the loop ran out and then called `memchr` anyway.

## 2c. Stage 4: one core as fast as it goes (built)

- **Vector skipping** (`skipSimd`, `strEndSimd`). A 32-byte block at a time (`VB`), each of quotes, backslashes and brackets found by one compare. In a block with no backslash, the bytes inside strings come from the running XOR of the quote bits, carried between blocks. Only brackets outside strings are walked for the depth. A block with a backslash is walked event by event, the byte after the backslash skipped.
- **Separators:** canonical jsonb's `": "` and `", "` are taken without a whitespace scan.
- **From the end** (`fieldSpanBack`): the walk's last key, when it is 5 bytes or longer, is looked for from its object's end. jsonb sorts keys by length, so long keys sit near the end. The steps before it go forward: reading a key backward means skipping its value backward, which for a large object such as `commit` costs more than the forward vector skip, which also gives the end the last step starts from. For `json`, from the end finds a repeated key's last value first, PostgreSQL's.
- **jsonb's scalar as an array of itself:** `'5'::jsonb -> 0` and `-> -1` give the scalar, as PostgreSQL's do (was NULL; found by fuzzing).
- **Not JSON, found in Q4 and Q5:**
  - aggregates' arguments, FILTERs and GROUP BY keys are folded (`bxFold`), as conditions already were. `INTERVAL '1 microsecond'` was parsed again for every row.
  - `'epoch'`, `'infinity'` and `'-infinity'` as a date or timestamp fold too: they are the same instant in every zone.
  - `timestamptz 'epoch'` is 1970-01-01 00:00:00+00 whatever the session's zone. It was local midnight: an old bug.
  - An interval times an integer is field by field (`ivalTimes`), not by decimals, and is "interval out of range" past the fields' ranges, as PostgreSQL's (was no error).
- **Checks:**
  - 33,000 fuzzed operator queries against PostgreSQL 18.6: random documents with brackets, quotes and backslashes in strings, long and escaped keys, chains of up to three keys, negative indexes, `json` and `jsonb`. No difference.
  - `exec_time` and `exec_tz` have the interval and `'epoch'` cases, regenerated.
  - Lexdb suite 457/457.
- **Result (boost off):** summed 6.26 to 4.33 s.

| query | stage 2b | stage 4 | PG 1 core |
|---|---:|---:|---:|
| Q1 | 989.8 | 605.0 | 363.4 |
| Q2 | 1,790.2 | 1,419.1 | 791.8 |
| Q3 | 2,486.1 | 1,706.4 | 721.7 |
| Q4 | 348.6 | 213.3 | 124.2 |
| Q5 | 648.2 | 387.4 | 144.3 |
| total, ms | 6,262.9 | 4,331.2 | 2,145.4 |

**Where the rest goes.** Q1 reads 1M documents for about 280 ms (rows decoded, each document a text value) before any JSON. The walk to `commit -> collection` is about 200 ms more. Q2 and Q3 also fetch each row the index range gives (about 95% and 59% of the table), by key.

- **Index-only scans of an expression index** would answer Q1 and Q2 from `idx_bluesky`'s entries: `collection` and `did` are its columns. Not built.
- **Skipping indexes** (`bloom_filter` and the others) do not help JSONBench: its conditions match in every block (`kind = 'commit'` is 99% of rows). They would help a selective condition on a JSON field (`data->>'did' = '...'`) once they take an expression, not only a column.

## 3. Next

- **Stage 2: parallel and batch** (now steps 5a and 5g of section 4).
  - **The problem:** these queries run on one core. The parallel aggregation (`canParAgg`) takes typed batch nodes (`BNode`) only, and a JSON operator is a generic call (`BNode.Gen`, which reads the session's zone: not a `par.map` kernel).
  - **The fix:** a node `BNode.Json(col, keys, asText, jsonb)` evaluated with the pure scanner, in `bEval` and `bEvalPure`, and allowed by `canParBNode`.
  - **Gain:** Q1 (a GROUP BY of a path) and Q2's conditions go parallel, about 4x. Q3-Q5's `to_timestamp(...)` and `timestamp 'epoch' + interval * x` need their own nodes, or `TsPart` over a computed column.
- **Stage 2b: conditions the index range implies (built).**
  - **The problem:** a row from `idx_bluesky`'s equality range was checked again against the three conditions on `kind`, `operation` and `collection` that chose it: three path walks per row. On 87k rows Q4's count took 1.7 s against 0.3 ms for an empty range.
  - **The rule** (`lexdb_plan.dropImplied`): a condition `expression = 'text'` whose expression is a column of the path's index, in its equality prefix with that value, is dropped from the level's conditions. Every entry the prefix reads has that value.
    - Only an expression's column, and a text value of a text expression: the key's equality is then the text's.
    - An IN list after the prefix keeps its own condition.
  - **No switch:** the level is marked (`Level.implied`), so the executor's switch to a scan (`firstSwitch`, optimizer 19) does not apply. `keeps`, which also reads rows in index order, is not used.
  - **Checks:** `exec_jsonops`' 20 more queries against PostgreSQL: a range over most of the table, other conditions, ORs, LIMIT, a join, GROUP BY, IN lists and arrays after the prefix, a row changed.
  - **Result:** summed 12.1 s to 6.3 s (Q4 2,454 to 349 ms, Q5 2,788 to 648 ms, Q2 2,611 to 1,790 ms). Point selects unchanged (PostgreSQL), T-SQL +17 instructions per statement.
- **Stage 3, if needed: a binary jsonb.**
  - **The problem:** a walk is linear in the bytes before the member. PostgreSQL's binary jsonb has an offset table per object (binary search on keys).
  - **Either:** keep the text and add a per-object index of member offsets, written with the value (a header the text output skips),
  - **or:** a binary format with a text writer.
  - Either changes the stored format: a store rewrite like `ciUpgrade`.

## 4. Plan: equal or beat PostgreSQL (2026-11-30)

**Where it stands.** Main is `0b6b9a87`, measured with CPU boost on, so a little quicker than the boost-off record in section 2c:

| | Q1 | Q2 | Q3 | Q4 | Q5 | total |
|---|---:|---:|---:|---:|---:|---:|
| lexdb (ms) | 480 | 1,190 | 1,370 | 187 | 335 | 3,560 |
| PG 1 core (ms) | 353 | 741 | 656 | 108 | 125 | ~2,000 |

PostgreSQL's plans:
- **Q1:** a sequential scan (272 ms), with 4 processes 106 ms.
- **Q2 to Q5:** `idx_bluesky`'s range, one index search each. Q3's `IN` is in the index condition, and Q4 and Q5 group in the index's order (`did` is its fourth column).

**Where lexdb's time goes** (perf, inclusive; and timings on a copy of the store):
- **Q1, 1M documents:**
  - the scan, documents decoded: 127 ms (`count(*) where data is not null`);
  - the per-row generic call: about 137 ms. `data->>'did' is not null`, a walk of three bytes, takes 264 ms. In the call, `bxEval` copies the whole document (`dup`, `memcpy`), then allocates the result value and frees it.
  - the walk to `commit -> collection`: about 170 ms more. `commit`'s whole value is skipped forward to find its end, and the last key is then looked for from there backward.
- **Q2:** fetching the rows the range gives, by key (`fillSorted`, `getManyIn`, `fingerTo`, `snapNode`): 34%, about 420 ns a key. The aggregate and its JSON walks: 61%.
- **Q3:** the same fetch, but of all 954,611 rows of the `commit`/`create` range. `collection IN (...)` is checked on each fetched document, and 588,328 rows are kept.
- **Q4, Q5:** the fetch about 32%. The rest is per-row generic evaluation of the time expressions, and 50k groups' accumulators (`newAcc`, `rt_arr_new`, `agg_finish`).

**An experiment that rules a thing out.** The five fields were copied into a plain table, `(k, o, c, d, t)`: what shredding JSON into columns would give.
- **A full scan of the copy:**
  - Q1's shape: 92 ms.
  - Q2's: 299 ms.
  - Q3's: 378 ms.
  - Q4's: 172 ms. This is slower than PostgreSQL's index path.
- **With an index on `(k, o, c, d)`:**
  - Q2's shape, index-only: 350 ms.
  - Q3's: 1,243 ms. The three `IN` lookups run on the row path, at 2.1 µs a row.
- **So:** columns alone do not win. The gaps are in the executor, and they apply to JSON and plain columns alike.

### The steps, in order

- **5a. Batch JSON nodes.**
  - **What:** `BNode.Json(col, keys, asText)`, and `BNode.JsonInt` for `(x ->> k)::bigint`.
  - **How:** the pure scanner reads the batch's column where it is, with no copy of the document. Its result is a slice of the column, or an integer, with NULL bits.
  - **Removes:** most of the ~137 ns a row of the generic call, on every query.
  - **Also:** it is the `par.map` kernel that 5g needs.
- **5b. A direction for each step of a chain.**
  - **The idea:** walking an object backward from its parent's end gives the object's end for free. Walking forward gives only its start, and the object must be skipped to find its end.
  - **Q1's path:** the top level's keys, sorted, are `did`, `kind`, `commit`, `time_us`. So `commit`'s end is found by stepping backward over one number. `collection` is `commit`'s longest key, so it is the last member. The walk becomes a few dozen bytes, not the whole `commit`.
  - **The rule:** a step goes backward when the step after it does, and when the members after it are short. Which is cheaper is measured on the statement's first batch, for each path (the bytes each way read), and kept for the statement.
  - **Aim:** the walk at under 40 ns, from about 170.
- **5c. Index-only reads of an expression index.**
  - **What:** a level that uses only expressions equal to an index's columns (the binder's normalised form, as range matching already uses) reads them from the entries.
  - **Q2:** read whole from `idx_bluesky`, with no fetch and no walk. The plain-column analogue takes 350 ms; PostgreSQL takes 741.
  - **Q3:** `collection` comes from the entry.
  - **Q4, Q5:** `did` comes from the entry.
  - **Q1:** a full index-only scan becomes a choice for the cost model.
  - **Note:** PostgreSQL cannot do this for expression indexes, so this is where lexdb can pull ahead.
- **5d. Conditions on the index entry before the fetch, and IN lists in the batch index path.**
  - **On the entry:** Q3's `collection IN (...)` is the index's third column. Checked on the entry, it cuts the fetch to 588k rows, and no walk is needed for the condition.
  - **The IN list:** an `IN` after the equality prefix gets a batch path. It now goes to the row path, at 2.1 µs a row.
- **5e. A dense fetch.**
  - **When:** a range's primary keys are a large share of the table: Q3 has 59%, and Q2 95% without 5c.
  - **How:** walk the table's leaves in key order and merge them with the sorted keys, instead of one descent (`fingerTo`) per key.
  - **Aim:** about the scan's 127 ns a row, instead of 420.
- **5f. Typed time and group accumulators.**
  - **The epoch expression:** `timestamptz 'epoch' + interval '1 microsecond' * n` is folded to a timestamp from microseconds. That is exact when the interval has only microseconds.
  - **Q3's hour:** `extract(hour from to_timestamp(n / 1000000))`, with integer `n`, becomes integer arithmetic.
  - **Accumulators:** `min` and `max` of a timestamp are kept as integers in the group's arena, not a value array per group.
  - **Helps:** Q3, Q4 and Q5. Like 5d and 5e, this is not JSON-specific: ClickBench and TPC-H shapes use the same paths.
- **5g. Parallel** (deferred before by the user: ask first).
  - **What:** `canParBNode` takes the JSON nodes, and Q1 runs on 4 cores.
  - **Needed for:** beating PostgreSQL's 4 processes on Q1 (106 ms). No other query is parallel in PostgreSQL.

### Aims (ms, single core unless marked; estimates)

| query | now | after 5a-5f | PG 1 core | PG 4 processes | steps |
|---|---:|---:|---:|---:|---|
| Q1 | 480 | ~200 (~60 with 5g) | 353 | 106 | 5a, 5b (5g) |
| Q2 | 1,190 | ~350 | 741 | 741 | 5c |
| Q3 | 1,370 | ~400 | 656 | 656 | 5a, 5c, 5d, 5e, 5f |
| Q4 | 187 | ~90 | 108 | 108 | 5a, 5c, 5f |
| Q5 | 335 | ~110 | 125 | 125 | 5a, 5c, 5f |
| total | 3,560 | ~1,150 | ~2,000 | ~1,740 | |

On one core this is about 1.7x quicker than PostgreSQL in total, with each query equal or better, except Q1 against its 4 processes. With 5g every query wins.

### Not now

- **Shredding JSON into hidden columns** (ClickHouse's JSON type): the experiment above shows lexdb's column scan with text conditions is 85-135 ns a row.
  - The cases:
    - `count(*) where k = 'commit'` on a dictionary column: 86 ms per 1M rows;
    - with two conditions: 134 ms;
    - `where t > 0`: 67 ms.
  - So shredding would mostly help Q1, and it changes the format. Revisit after 5a-5f.
  - **A separate finding:** an equality on a dictionary column should compare the leaf's entries once and then the codes. 86 ms suggests it does not. Worth its own look, for ClickBench too.
- **Binary jsonb, or a per-object offset table** (stage 3): only if 5b leaves the walk above ~60 ns.

### Checks for each step

- `exec_jsonops` against PostgreSQL 18.6, with new cases for:
  - index-only expressions,
  - `IN` on an entry,
  - a dense fetch with a row changed in the transaction,
  - the folded epoch expression at the interval's limits,
  - NULL and missing paths.
- The stage 4 fuzzer (33,000 operator queries) rerun for 5a and 5b: the batch node and the row path must agree.
- The lexdb suite.
- Point selects unchanged (instructions per statement, A/B).
- JSONBench 1M after each step, boost off.
- After 5f, the first 10M run: index-only and the dense fetch must hold at a table ten times the cache's share. Every result goes in design/lexdb-benchmarks.md.

## 5. Built: steps 5a, 5c, 5d, 5f (2026-11-30)

**Result** (`bench/jsonbench/run.sh`, boost off, warm median of 3; `964ddd28`; raw in `saved/results/2026-11-30-jsonbench/1m-stage5/`):

| query | stage 4 | now | PG 1 core | PG 4 processes |
|---|---:|---:|---:|---:|
| Q1 | 605.0 | **96.0** | 373.3 | 110.1 |
| Q2 | 1,419.1 | **167.9** | 814.1 | 812.7 |
| Q3 | 1,706.4 | **480.7** | 714.5 | 711.7 |
| Q4 | 213.3 | **99.3** | 123.1 | 122.9 |
| Q5 | 387.4 | **130.1** | 143.5 | 143.5 |
| total, ms | 4,331.2 | **974.0** | 2,168.5 | 1,900.9 |

All on one core, all five answers PostgreSQL's.

- **5a. JSON paths as batch columns** (`ae3d145a`).
  - **What:** a `->>` path of a json or jsonb column, its keys constants (`jsonDerOf`), is read once per batch into a text column after the table's (`deriveJson`, `lexdb_json.pathTextInto`). Conditions, keys and calls then read it as any text column: no value per row, no copy of the document.
  - **Errors:** `->>` raises none on a stored value, so every row of a batch is read before the conditions narrow it.
  - **Keys:** a GROUP BY key the kernels do not run is grouped by its values (`BT_VALS`, a Gen, `encHashVal` as the row path groups); `exec_aggsets` now groups all 336 of its queries in batches.
- **5d. IN lists on an index expression** (`ac877e0b`, `964ddd28`).
  - **Lookups:** `exprInList` gives an index expression the lookup per value a column has (Q3: 588k rows, not the commit/create range's 954k), and an index's IN lookups read their rows in key order (`sortable`).
  - **The prefix's text:** a lookup or equality range is a prefix's range (`hi = succ(lo)`), so every row of it has the parts `lo` holds whole (`scanPrefixTexts`). A JSON column that is such a part takes that text instead of a walk (Q3's collection: 509 to 395 ms).
- **5c. Expression indexes read alone** (`d5b732b8`).
  - **When:** every JSON column of a batch aggregate is a part of the index its range reads, and nothing else of the table is read. Then the batches are the index's entries (`lexdb_access.fillIxTexts`: the wanted text parts decoded, the others skipped by their codes).
  - **Whole table:** a whole table's scan reads instead the whole of an index without a predicate that has every JSON column as a part (Q1: 306 to 75 ms).
  - **Output rows:** a group's first row (the outputs' columns) is the row of the entry that made it, read by key. A document read after grouping only inside GROUP BY expressions of its paths (`condSafe`) is not read at all: the group keeps the first row's path texts, and its first row gets a document made from them (`jsonSynthPlan`, `jsonSynthDoc`, members in jsonb's order).
  - **PostgreSQL:** it cannot read an expression index alone; this is most of Q2's lead (168 against 813 ms).
- **5f. Typed nodes** (`ec58776b`).
  - **The nodes:** `TextInt` (a text column cast to an integer), `TsMicros` (`'epoch' + interval of microseconds * n`, min and max only: `BSpec.tz`), `TzPart` (a key `extract(hour|minute FROM to_timestamp(n))` in the session's zone).
  - **Past the fast path:** each node takes the row path's own function for the row (`castTo`, `binOp`, the key's generic step), so values and errors are the row path's.
- **Top N over many groups** (`2bfb3ea5`).
  - **Min and max:** `ORDER BY min(...)/max(...) LIMIT n` cuts the groups before their rows are made (an integer kernel, no NULL group).
  - **An expression of the aggregates:** an ORDER BY expression of the aggregates alone (`TopAgg.keyExpr`) is evaluated per group from its accumulators (`finishKey`, `accsPeek`), and only the first n groups' rows are made (Q5: 206 to 108 ms).
  - **Accumulators:** an accumulator's DISTINCT set is made at its first value.
- **Checks:** `tests/lexdb/run/exec_jsoncols.lxl`, 72 queries, each run with batches on and off (the row engine as the reference):
  - escapes, arrays, NULL and missing members, json and jsonb;
  - casts' limits and errors, overflow past a timestamptz's range, another time zone;
  - index reads in a transaction that inserted and deleted rows of the range;
  - top-N over 20,000 groups with NULL groups, ties, NULLS FIRST and LAST, a second key, OFFSET.
  - Counters show each new path ran. Suite 470/470 at each commit.

- **5e, in part: integer key chunks** (`4b30c030`).
  - **The problem:** an index range read in key order collected 262,144 primary keys a chunk, as texts (about 50 bytes each). At 10M documents a chunk's keys were 2.6% of the table, so each key was a descent of its own.
  - **The change:** keys of 8 bytes (an integer primary key's, a row id's) are held as their integers and sorted by `radixPerm`, 2,097,152 a chunk (16 MB).
  - **Result:** 10M Q3 5.93 to 3.72 s (boost on).
- **EXPLAIN ANALYZE** says when a batch aggregate read its JSON paths from an index alone (`Counts.ixAlone`).

**Result after these, and the first 10M run** (boost off; `4b30c030`; raw `saved/results/2026-11-30-jsonbench/1m-stage5b/`, `10m-stage5b/`):

| query | 1M | PG1 | PG4 | 10M | PG1 | PG4 |
|---|---:|---:|---:|---:|---:|---:|
| Q1 | **96.7** | 373.3 | 110.1 | **975.9** | 3,620.1 | 1,382.2 |
| Q2 | **167.4** | 814.1 | 812.7 | **1,719.3** | 8,442.6 | 8,478.5 |
| Q3 | **377.3** | 714.5 | 711.7 | 4,589.2 | 8,439.3 | **3,508.6** |
| Q4 | **90.8** | 123.1 | 122.9 | **986.1** | 1,330.8 | 1,333.3 |
| Q5 | **120.5** | 143.5 | 143.5 | **1,201.4** | 1,528.3 | 1,527.1 |
| total, ms | **852.7** | 2,168.5 | 1,900.9 | **9,471.9** | 23,361.1 | 16,229.7 |

At 10M, PostgreSQL runs Q3 with 4 processes; it is the one query where that is ahead of LexDB's one core.

**Tried and dropped:** decoding a document that is read only by its JSON columns as a batch text column (its bytes in
the batch's one buffer, no value per row). Q3 did not change (311 to 316 ms) and Q4 and Q5 were slower (77 to 87 ms,
100 to 113 ms): the text decode of a long value costs more than the value's copy.

**Not built:**
- **5b (direction per step):** Q1 and Q2 no longer walk documents, and Q3's collection comes from the lookup. Walks remain for `time_us`, found from the end already.
- **The rest of 5e:** fetching rows by key is still the largest part of Q3 (65% at 10M). About a quarter of Q3 is decoding each fetched row's document into a value, when only `time_us` is needed. Reading the path from the leaf's bytes during the decode would save that copy.
- **5g (parallel):** deferred by the user.
- **EXPLAIN:** still names the path the planner chose, not the index the batches read alone.

## 6. Cold, compressed, and building JSON (2026-12-01)

**JSONBench disk-cold and compressed** (`b5d8bb46`; `bench/jsonbench/run.sh` with `JB_COLD=1`, `JB_LEXDB_AM=compressed`):

| total | LexDB | LexDB compressed | PG 1 core | PG 4 proc |
|---|---:|---:|---:|---:|
| 1M warm | 875 ms | **816 ms** | 2,284 ms | 1,976 ms |
| 10M warm | 9.72 s | **8.75 s** | 23.37 s | 16.36 s |
| 1M cold | 2.79 s | **2.25 s** | 21.56 s | 21.21 s |
| 10M cold | 29.33 s | **24.29 s** | 218.53 s | 179.02 s |
| table + index, 1M / 10M | 0.59 / 6.07 GB | **0.18 / 2.35 GB** | 0.73 / 7.40 GB | |

- **Cold:** Q1 and Q2 read the index alone and stay near their warm times (Q2 at 10M: 2.77 s against PostgreSQL's 65.7 s,
  which reads every document). Q3-Q5 fetch documents by key, which is most of their cold time.
- **Compressed:** faster warm and cold, since a leaf holds two to three times the documents and Q3-Q5's fetches read
  fewer pages. A first compressed run straight after its load was slower (1,187 ms): the load's checkpoint was still
  compressing leaves during the queries. The harness now takes a `CHECKPOINT` after a load.
- **Plans:** each run keeps every query's `EXPLAIN ANALYZE` per mode (`explain-*.txt`), so the same-index claim is checked
  each time.

**JSON output** (`bench/jsonout`, ten queries building JSON from TPC-H SF1). It needed:

- whole rows as JSON: `to_json(t)`, `row_to_json(t)`, `to_jsonb(t)`, `json_agg(t)`, `jsonb_agg(t)` of a FROM item
  (`lexdb_bind.wholeRowJson`: the item's columns as alias.* gives them; `Names.rows` makes the statement read every
  column, since `narrow` sees only names; +7 instructions per point select for the flag);
- PostgreSQL's json text: `json_agg` (", " between values, a new line before rows and arrays), `json_build_array`,
  `json_object_agg` (`{ "k" : v }`), and a json or jsonb value inside them copied as it is, not parsed and rewritten.

Then all ten answers are PostgreSQL's byte for byte. lexdb leads on pages of rows, objects and arrays (1.35-1.86x) and
trails on nested pages (1.18-1.31x) and bulk exports (1.14-2.81x).

**Next for JSON output:** build documents in the batch engine. A `json_build_object` of columns is a text column made
per batch (the keys' quoted text written once; each value's JSON text appended from the batch's typed columns). A
lateral `json_agg` keyed by its parent's key is a grouped aggregate over the child table, joined back by the key, not
a subquery per parent row (q6, q8: 19,313 and 5,908 parents).

## 7. Skipping indexes on a JSON path and on a JSON column (built 2026-12-01)

Skipping indexes (`lexdb_skip`) summarise one plain column per leaf (`minmax`, `set`, `bloom_filter`, `ngrambf`,
`tokenbf`); queries find a summary by its column's place (`SkipQuery.strPl`, `likePl`, `tokPl`, ...).

- **On a path's text:** `CREATE INDEX i ON t USING ngrambf ((data -> 'commit' ->> 'text'))`, any of the five methods
  (`SkipMeta.xmode = XM_PATH`, the keys in `xkeys`, as `t`/`i` and a name or number). Each leaf's summary is of
  `lexdb_json.pathTextInto` of each document (`buildIdxX`, the documents from `leafTexts`: a column leaf's dictionary or
  texts, or a row leaf's rows).
- **On a whole column:** `bloom_filter`, `ngrambf` or `tokenbf` on a `json` or `jsonb` column (`XM_ALL`): `bloom_filter`
  summarises every scalar value (`lexdb_json.docScalars`: a string unescaped, a number or boolean as written), `ngrambf`
  and `tokenbf` the document's text and the strings that held an escape. `minmax` and `set` are refused.
- **Places:** an expression's summaries are at a place past every table's (`XPL_BASE` + a number interned from the
  column's place, the mode and the keys: `xplaceOf` for a meta, `xplaceFind` for a query, which adds no filter for a place
  no meta has).
- **Queries:** `lexdb_pipe.xSkipAdd` reads the bound conditions before JSON paths become batch columns (both the
  aggregate's scan and `runScan`): a path compared with a text constant, `LIKE`/`ILIKE` of a simple pattern, `has_token`,
  and `jsonb @>` a constant (each scalar of it, at the column's `XM_ALL` place). An equality with a constant that could be
  an object's or array's text (`{`, `[`) is not given to `XM_ALL`.
- **Checks:** `tests/lexdb/run/exec_skip_json.lxl`: each query on the indexed table and its twin without; the same rows,
  and skipping where it should; escaped strings, decimals, an object's text, rows inserted after, a reopen.

**Summaries kept on disk: removed (two wrong-answer bugs found here).**

- Summaries were kept by page number in each index's companion tree (at `CREATE INDEX` and `ANALYZE`) and read before a
  page, to skip it without reading it after a restart. A freed page's number is given to other nodes: an `UPDATE` of every
  row twice gives the leaves their first pages back, so the summaries of the rows before were read for the rows after,
  and a matching row was skipped, after a restart and in the same process (`exec_skip_reuse`: 0 rows for 1).
- A page with one index's summary loaded and another's not (a saturated one is not kept) had the other's filled with an
  empty summary, which says the page holds no value: every page skipped (`exec_skip_json`, several indexes).
- A tree's root's page and checksum do not tell one write of a tree from another either: after two rewrites the root's
  bytes came back the same (the leaves' pages reused in the same order). Nothing on a page or in the checkpoint's list
  of roots says which checkpoint wrote it, so no summary kept by page number can be trusted.
- Now none is kept or read. `CREATE INDEX` builds its index's summaries (the scan in `buildAndPersistIndex`); a scan
  builds those of the indexes its query uses (`wantQuery`: `TreeSkip.want` and a new epoch when a query uses one more;
  a node made under an older epoch is made again when visited). Summary building got cheaper: one splitmix64 hash per
  gram or integer for double hashing, power-of-two masks, the one bits counted as set (not a popcount per leaf), and each
  gram's word rolled.
- **Cost:** the first query after a restart reads every block and builds the summaries it needs. ClickBench 1M q19-q23
  with three skipping indexes, disk-cold: 744-1,486 ms (no index 349-573 ms; summaries kept on disk 725-1,102 ms);
  warm 8.4-80.4 ms.
- **To get back skipping before reading after a restart:** a write epoch on disk, the checkpoint number that wrote each
  page (in its header, or each tree's in the checkpoint's list of roots). Then a root that is the same page with the same
  epoch is the same tree, and summaries kept with that identity hold. That is an on-disk format change.
- **Update (coarse-grained persistent skipping indexes, `design/lexdb.md` 9.155):** per-child RLE write epochs in
  `T_INTERNAL` (`b[13] = 1`) and inline/list root write epochs in `Meta` now give every clean node an immutable
  `(diskPageNo, writeCkpt)` identity (100% backwards-compatible with legacy `b[13] = 0` files). Skipping indexes persist
  coarse chunk and internal-node summaries keyed by `(disk, ckpt, chunkIdx)` in per-index `DiskMap`s (absent slots
  always default to saturated), restoring cold-restart skipping from the first query while staying safe under page reuse.

**Needle queries** (JSONBench 1M, `d6bf4cd8`; `docs/lexdb/performance.md` JSON): one user's events 259 ms, 82 ms with a
`bloom_filter ((data ->> 'did'))` (PostgreSQL 0.15 ms: JSONBench's index read past its three leading columns, PostgreSQL
18's skip scan); a rare word 501 ms, 109 ms with `ngrambf` (PostgreSQL 278 ms, 92 ms on 4); `@>` 3,273 ms, 268 ms with
`bloom_filter (data)` (PostgreSQL 184 ms, 64 ms on 4).

**Gaps found, next:**
- `@>` (`#jsonb_contains`) runs a row at a time and parses each document: a batch node over the document's text (the
  containment of a constant checked by walking the text, as `->>` does) is the fix.
- A B-tree index read past leading columns with few distinct values (skip scan: a range per value of the leading columns),
  as PostgreSQL 18 does; JSONBench's index has `kind`, `operation`, `collection` first, `did` fourth.

## 8. JSON output a batch at a time (built 2026-12-01, `6a4d94ca`, `66901a98`)

The JSON output suite (`bench/jsonout`) started at 1.22 of PostgreSQL's time: JSON was built a row at a time (a value
and a tree per row), and a lateral `json_agg` ran its subquery once per parent row (19,313 runs for q6).

- **Objects a batch at a time:** `BNode.JsonObj` (an output) and `genJsonVals` (a compiled expression: an aggregate's
  argument, `json_agg`'s whole row) write each row's text from the batch's typed columns: integers, booleans, texts
  and numerics as units directly, other values by `lexdb_json.valueInto`. The text around the values (braces,
  separators, keys quoted, colons; jsonb's key order and its last duplicate) is made once (`jsonObjBuild`). A
  timestamp in JSON is now ISO 8601, as PostgreSQL writes it.
- **Lateral subqueries per batch of parents:** `latBatchOf` (at planning) keeps a LATERAL aggregate subquery's statement
  when its one outer value is a column in a WHERE conjunct `inner = outer` (no GROUP BY, HAVING, LIMIT, DISTINCT,
  ORDER BY; no column outside its aggregates). `lexdb_pipe.latRows` asks for a batch's rows at once first;
  `lexdb_exec.latPrefetch` runs the statement with `inner IN (the batch's keys)`, grouped by `inner` (planned like a
  top-level query: `newScopeIn`, `bindSel`, `pipeSel`), and keeps each key's row for the batch (`SubStat.lat`, read
  first by `latAsk`); a key with no rows gets the subquery's row over no rows (its run with NULL). Only integer keys
  (equal integers are the same key, and a key absent from the groups has no rows); any other key, or a statement that
  does not plan or run, turns it off and the rows run one by one as before. Its state lives on `SubStat`, which a
  statement without subqueries never makes: point selects pay nothing.
- **Key lists read together:** an index's list of key ranges (`src.multi`) is read into full batches (`rangesPick`)
  in the aggregate driver and in a join's first level, not a batch per key (q8's orders level: 3,974 batches to 35).

| query | `9f0f5764` | `66901a98` | PG 1 core |
|---|---:|---:|---:|
| q2 `to_jsonb`, 150,000 rows | 608.0 | **122.0** | 439.0 |
| q4 `jsonb_build_object`, 228,637 rows | 748.4 | **221.0** | 656.9 |
| q6 orders with lines, 19,313 | 498.6 | **178.8** | 220.2 |
| q8 customers, orders, lines, 5,908 | 1,425.7 | 737.6 | 730.6 |
| q10 one array of 150,000 rows | 367.7 | 183.0 | 133.9 |
| geomean of the ten / PG 1 core | 1.22 | **0.59** | |

**Left:** q10's `json_agg` of 150,000 rows sorts values and joins texts at the end; q8's two levels still make an
object per order through the scalar evaluator at the outer level. A batch `json_agg` (texts appended as each batch is
eaten, its ORDER BY a sort of keys) is next.
