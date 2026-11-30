# JSONBench (LexDB vs PostgreSQL)

[JSONBench](https://github.com/ClickHouse/ClickBench/tree/main/json) is ClickHouse's benchmark for analytics on JSON,
now part of ClickBench: the Bluesky event stream (one JSON document per event, files of one million each) loaded into
one JSONB column, and five analytical queries (event counts by collection, distinct users, events per hour, users'
first posts and activity spans). It publishes results for 27 systems, PostgreSQL among them. It is the generally used
comparison for SQL over JSON, and its PostgreSQL entry runs on LexDB unchanged: the same `ddl.sql` (`data JSONB
COMPRESSION lz4 NOT NULL` and a five-expression index), the same load (one `\copy` per file, `on_error ignore`, after
its document filter), and the same `queries.sql`.

JSONBench's files are CC BY-NC-SA 4.0, so `fetch.sh` downloads them (from a pinned ClickBench commit) instead of
keeping copies here; the data comes from ClickHouse's public bucket into `~/Work/lexdb-bench/jsonbench-data`.

## Running

```sh
lexell/compiler/out/lxlc lexell/cmd/lexdb.lxl -O -o /tmp/lexdb
lexell/bench/jsonbench/run.sh /tmp/lexdb ~/jsonbench-1m 1 3      # 1M documents (1 file, 135 MB download)
lexell/bench/jsonbench/run.sh /tmp/lexdb ~/jsonbench-10m 10 3    # 10M
```

`JB_ONLY=lexdb` or `JB_QUERIES=1,4` repeat a part without reloading (a workdir keeps its loaded servers).

## How it differs from JSONBench's own runs

- Like `bench/clickbench/run.sh`: both servers on CPUs 0-3, CPU boost off, PostgreSQL 18 on one core (`pg1`) and with
  4 processes (`pg4`, `max_parallel_workers_per_gather = 3`), PostgreSQL's memory settings as there
  (`shared_buffers` 8 GB here).
- Warm only: one untimed run, then the median (and best) of 3. JSONBench's first run of each query follows a drop of
  the page cache, which needs root.
- The answers are compared: an md5 of each query's rows against PostgreSQL's (Q1's sorted, since it orders by a count
  that ties).
- Load time and size are reported, which JSONBench leaves out for its comparisons.
