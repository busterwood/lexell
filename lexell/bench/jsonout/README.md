# JSON output

Ten queries that build JSON documents from TPC-H's tables in SQL and return them, lexdb against PostgreSQL. This
is the other half of JSON work: [JSONBench](../jsonbench/README.md) reads paths out of stored documents, and this
suite makes documents and sends them to the client, the way an API's database layer does.

There is no standard benchmark for this, so the queries are this repository's own. Their shapes are the SQL that
GraphQL and REST layers over PostgreSQL generate (Hasura, PostGraphile, PostgREST): `to_json` of a row,
`json_build_object`, and nested arrays from `json_agg` in a `LEFT JOIN LATERAL`. Each shape runs twice: once as an
API page (customers 1000-1009, or one day) and once as an export (thousands to hundreds of thousands of documents).

| query | shape | size | documents returned |
|---|---|---|---|
| q1 | `to_json(row)` | page | a customer range's orders |
| q2 | `to_jsonb(row)` | bulk | every customer (150,000) |
| q3 | `json_build_object` per row | page | one day's orders |
| q4 | `jsonb_build_object` per row | bulk | a year's orders |
| q5 | order with its line items (`json_agg` in a lateral join) | page | a customer range's orders |
| q6 | order with its line items | bulk | a month's orders |
| q7 | customer, orders, line items (two levels) | page | customers 1000-1009 |
| q8 | customer, orders, line items | bulk | one nation's customers |
| q9 | the whole result as one array (`json_agg` of rows) | page | a customer range's orders |
| q10 | the whole result as one array | bulk | every customer |

Every query has an `ORDER BY`, in its `json_agg` calls too, so each answer has one right text: lexdb's must be
PostgreSQL's byte for byte (the harness compares the md5 of the rows), spacing and key order included (`json` keeps
`" : "` between key and value; `jsonb` prints `": "` and orders its keys).

## Running it

It uses a TPC-H scale factor 1 workdir from [bench/tpch](../tpch/README.md) and that harness, with these queries in
place of TPC-H's:

```sh
lexell/compiler/out/lxlc lexell/cmd/lexdb.lxl -O -o /tmp/lexdb
lexell/bench/jsonout/run.sh /tmp/lexdb ~/tpch 3
```

Results go to `WORKDIR/out-jsonout` (`summary.md`). The servers are pinned and the CPU clock fixed as in TPC-H's
runs; `TPCH_ONLY`, `TPCH_QUERIES` and the harness's other settings apply.
