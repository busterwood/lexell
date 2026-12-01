#!/bin/bash
# run.sh: JSON output, lexdb against PostgreSQL: documents built from TPC-H's tables in SQL and returned.
#
#   bench/jsonout/run.sh LEXDB_BINARY TPCH_WORKDIR [RUNS]
#
# TPCH_WORKDIR is a bench/tpch workdir at scale factor 1; bench/tpch/run.sh loads it first when it is not loaded yet
# (bench/tpch/README.md). The ten queries in queries/ run in place of TPC-H's, through the same harness: lexdb, then
# PostgreSQL on one core (pg1) and with 4 processes (pg4), each query's answer checked against PostgreSQL's (its
# rows' md5). Every setting of bench/tpch/run.sh applies (TPCH_ONLY, TPCH_CPUS, ...).
#
# Results: TPCH_WORKDIR/out-jsonout (TPCH_OUT to change it).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
if [ $# -lt 2 ]; then
    sed -n '2,12p' "$0" >&2
    exit 2
fi
mkdir -p "$2"
export TPCH_QUERY_DIR=$HERE/queries
export TPCH_OUT=${TPCH_OUT:-$(realpath "$2")/out-jsonout}
export TPCH_TITLE=${TPCH_TITLE:-JSON output over TPC-H SF1}
exec "$HERE/../tpch/run.sh" "$1" "$2" 1 "${3:-3}"
