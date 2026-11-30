#!/bin/bash
# fetch.sh: JSONBench's PostgreSQL files and its Bluesky data, for run.sh.
#
#   bench/jsonbench/fetch.sh WORKDIR SIZE
#
# SIZE is millions of documents: 1, 10, 100 or 1000 (the first SIZE files of one million each, 135 MB gzipped
# apiece). The data goes to JB_DATA (default ~/Work/lexdb-bench/jsonbench-data), shared by every WORKDIR. JSONBench's
# DDL, queries and document filter come from ClickBench's json directory at a pinned commit (JB_COMMIT): they are
# CC BY-NC-SA 4.0, so they are fetched, not kept in this repository. Writes WORKDIR/src/{ddl.sql,queries.sql,
# filter-documents.py} and WORKDIR/queries/q1.sql ... q5.sql (JSONBench's Q1 to Q5), and prints the data directory.
set -euo pipefail

if [ $# -lt 2 ]; then
    sed -n '2,11p' "$0" >&2
    exit 2
fi
W=$1
SIZE=$2
case "$SIZE" in 1|10|100|1000) ;; *) echo "fetch.sh: SIZE is 1, 10, 100 or 1000" >&2; exit 2 ;; esac
DATA=${JB_DATA:-$HOME/Work/lexdb-bench/jsonbench-data}
COMMIT=${JB_COMMIT:-db833251fe45284b42b62dfd8da18f05ff5319d8}
RAW=https://raw.githubusercontent.com/ClickHouse/ClickBench/$COMMIT/json

mkdir -p "$W/src" "$W/queries" "$DATA"
for f in postgresql/ddl.sql postgresql/queries.sql lib/filter-documents.py; do
    out="$W/src/$(basename "$f")"
    if [ ! -s "$out" ]; then
        curl -sS --fail -o "$out.tmp" "$RAW/$f"
        mv "$out.tmp" "$out"
    fi
done
n=0
while IFS= read -r q; do
    [ -n "$q" ] || continue
    n=$((n + 1))
    printf '%s\n' "$q" > "$W/queries/q$n.sql"
done < "$W/src/queries.sql"
[ "$n" -eq 5 ] || { echo "fetch.sh: expected 5 queries, found $n" >&2; exit 1; }

for i in $(seq 1 "$SIZE"); do
    f=$(printf 'file_%04d.json.gz' "$i")
    if [ ! -s "$DATA/$f" ]; then
        echo "fetch.sh: $f" >&2
        curl -sS --fail -o "$DATA/$f.tmp" "https://clickhouse-public-datasets.s3.amazonaws.com/bluesky/$f"
        mv "$DATA/$f.tmp" "$DATA/$f"
    fi
done
echo "$DATA"
