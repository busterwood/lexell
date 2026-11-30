#!/bin/bash
# run.sh: JSONBench (Bluesky events in one JSONB column, 5 analytical queries), lexdb against PostgreSQL.
#
#   bench/jsonbench/run.sh LEXDB_BINARY WORKDIR [SIZE] [RUNS]
#
# SIZE: millions of documents, 1 (default), 10, 100 or 1000. Use one WORKDIR per size. RUNS (default 3): timed runs
# of each query after one untimed warm run; the median and the best are reported.
#
# Env:
#   JB_ONLY=lexdb,pg1,pg4     modes to run (default all three)
#   JB_QUERIES=1,3            subset of the queries
#   JB_CPUS=0-3               CPUs both servers are confined to
#   JB_BOOST=off              CPU boost: off (fixed clock, default) or keep
#   JB_DATA                   the data files' directory (fetch.sh)
#   PG_SHARED_BUFFERS=8GB
#   QUERY_TIMEOUT=600         seconds per query
#   LEXDB_CACHE_MB=N          passed to lexdb when set
set -euo pipefail
export LC_ALL=C

HERE=$(cd "$(dirname "$0")" && pwd)
if [ $# -lt 2 ]; then
    sed -n '2,17p' "$0" >&2
    exit 2
fi

BIN=$(realpath "$1")
W=$2
SIZE=${3:-1}
RUNS=${4:-3}
mkdir -p "$W"
W=$(realpath "$W")

DBUSER=jb
DBNAME=bluesky
LPORT=${LEXDB_PORT:-5596}
PPORT=${PG_PORT:-5597}
OUT=$W/out
UNIT_L=jb-lexdb
UNIT_P=jb-pg
PG_SHARED_BUFFERS=${PG_SHARED_BUFFERS:-8GB}
QUERY_TIMEOUT=${QUERY_TIMEOUT:-600}
JB_CPUS=${JB_CPUS:-0-3}
MODES=${JB_ONLY:-lexdb,pg1,pg4}
MODES=${MODES//,/ }

want() {
    case " $MODES " in
        *" $1 "*) return 0 ;;
        *) return 1 ;;
    esac
}

for m in $MODES; do
    case $m in
        lexdb|pg1|pg4) ;;
        *) echo "run.sh: unknown mode '$m' in JB_ONLY" >&2; exit 2 ;;
    esac
done

[ -x "$BIN" ] || { echo "run.sh: $BIN is not an executable" >&2; exit 2; }
for c in psql systemd-run python3 curl; do
    command -v $c >/dev/null || { echo "run.sh: $c is not on PATH" >&2; exit 2; }
done
POSTGRES=${POSTGRES:-$(command -v postgres || true)}
[ -n "$POSTGRES" ] || { echo "run.sh: postgres is not on PATH (set POSTGRES)" >&2; exit 2; }
INITDB=$(dirname "$POSTGRES")/initdb

psql_at() {
    local port=$1; shift
    psql -X -q -v ON_ERROR_STOP=1 -h 127.0.0.1 -p "$port" -U "$DBUSER" -d "$DBNAME" "$@"
}

psql_admin() {
    local port=$1 db=$2; shift 2
    psql -X -q -v ON_ERROR_STOP=1 -h 127.0.0.1 -p "$port" -U "$DBUSER" -d "$db" "$@"
}

stop() {
    systemctl --user stop "jb-$1" 2>/dev/null || true
    systemctl --user reset-failed "jb-$1" 2>/dev/null || true
}

BOOST_FILE=/sys/devices/system/cpu/cpufreq/boost
BOOST_WAS=$(cat "$BOOST_FILE" 2>/dev/null || echo unknown)
BOOST_SET=
restore_boost() {
    if [ -n "$BOOST_SET" ]; then
        sudo -n /usr/local/sbin/cpu-boost on || echo "run.sh: could not turn CPU boost back on" >&2
        BOOST_SET=
    fi
}
trap 'stop lexdb; stop pg; restore_boost' EXIT
trap 'exit 130' INT TERM

wait_up() {
    local port=$1 db=$2 unit=$3
    for _ in $(seq 300); do
        psql_admin "$port" "$db" -Atc 'select 1' >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    echo "run.sh: $unit did not start" >&2
    journalctl --user -u "$unit" -n 20 --no-pager || true
    exit 1
}

start_lexdb() {
    stop lexdb
    local envargs=() cap=() v
    for v in LEXDB_CACHE_MB LXL_PAR; do
        if [ -n "${!v:-}" ]; then envargs+=(--setenv="$v=${!v}"); fi
    done
    if [ -n "$JB_CPUS" ]; then cap+=(-p "CPUAffinity=$JB_CPUS"); fi
    local args=("$W/lexdb" "127.0.0.1:$LPORT")
    if [ -n "${LEXDB_CACHE_MB:-}" ]; then args+=(--cache-mb "$LEXDB_CACHE_MB"); fi
    systemd-run --user --quiet --collect -u "$UNIT_L" -p TimeoutStopSec=30 "${cap[@]}" "${envargs[@]}" "$BIN" "${args[@]}"
    wait_up "$LPORT" lexdb "$UNIT_L"
}

start_pg() {
    stop pg
    local cap=()
    if [ -n "$JB_CPUS" ]; then cap+=(-p "CPUAffinity=$JB_CPUS"); fi
    mkdir -p "$W/psock"
    systemd-run --user --quiet --collect -u "$UNIT_P" -p TimeoutStopSec=60 "${cap[@]}" \
        "$POSTGRES" -D "$W/pg" -k "$W/psock" -p "$PPORT" \
        -c listen_addresses=127.0.0.1 -c shared_buffers="$PG_SHARED_BUFFERS" \
        -c effective_cache_size=34GB -c work_mem=256MB -c maintenance_work_mem=2GB \
        -c random_page_cost=1.1 -c effective_io_concurrency=200 -c max_wal_size=16GB
    wait_up "$PPORT" postgres "$UNIT_P"
}

# JSONBench's load (json/postgresql/load): the table and its index first, then one COPY per file of the documents
# that are JSON objects, \u0000 taken out, every line one value (CSV with quote and delimiter that never occur);
# then VACUUM ANALYZE. Writes OUT/load-LABEL.tsv: documents, load ms, analyze ms, size in bytes (SQL), size on disk.
load_bluesky() {
    local port=$1 label=$2 dir=$3
    psql_at "$port" -f "$W/src/ddl.sql"
    local t0 t1 a1 n f
    t0=$(date +%s%N)
    for f in $(ls "$DATA"/file_*.json.gz | head -n "$SIZE"); do
        gzip -dc "$f" | python3 -I "$W/src/filter-documents.py" | sed 's/\\u0000//g' |
            psql_at "$port" -c "\\copy bluesky FROM STDIN WITH (format csv, quote e'\\x01', delimiter e'\\x02', escape e'\\x01', on_error ignore)"
    done
    t1=$(date +%s%N)
    psql_at "$port" -c 'VACUUM ANALYZE bluesky'
    a1=$(date +%s%N)
    n=$(psql_at "$port" -Atc 'SELECT count(*) FROM bluesky')
    local sz disk
    sz=$(psql_at "$port" -Atc "SELECT pg_total_relation_size('bluesky')" 2>/dev/null || echo 0)
    sync
    disk=$(du -sb "$dir" | cut -f1)
    printf '%s\t%d\t%d\t%s\t%s\n' "$n" $(( (t1 - t0) / 1000000 )) $(( (a1 - t1) / 1000000 )) "$sz" "$disk" > "$OUT/load-$label.tsv"
    printf 'load  %-6s %10s documents  %8d ms load  %7d ms analyze  %s bytes (SQL)  %s bytes on disk\n' \
        "$label" "$n" $(( (t1 - t0) / 1000000 )) $(( (a1 - t1) / 1000000 )) "$sz" "$disk"
}

run_bench() {
    local label=$1 unit=$2 port=$3 pgoptions=$4
    local cmd=(python3 "$HERE/../clickbench/bench.py" --label "$label" --unit "$unit"
        --port "$port" --user "$DBUSER" --db "$DBNAME"
        --queries "$W/queries" --out "$OUT/$label.tsv"
        --runs "$RUNS" --timeout $((QUERY_TIMEOUT + 30)) --unordered q1)
    if [ -n "${JB_QUERIES:-}" ]; then cmd+=(--only "$JB_QUERIES"); fi
    if [ "$label" = lexdb ]; then
        cmd+=(--pre "SET max_statement_mem = 0; SET statement_timeout = '${QUERY_TIMEOUT}s';")
    else
        pgoptions="$pgoptions -c statement_timeout=${QUERY_TIMEOUT}s"
    fi
    set +e
    if [ -n "$pgoptions" ]; then
        PGOPTIONS="$pgoptions" "${cmd[@]}" 2>&1 | tee "$OUT/$label.log"
    else
        "${cmd[@]}" 2>&1 | tee "$OUT/$label.log"
    fi
    local r=${PIPESTATUS[0]}
    set -e
    return "$r"
}

mkdir -p "$OUT"
DATA=$("$HERE/fetch.sh" "$W" "$SIZE")

case "${JB_BOOST:-off}" in
    keep) ;;
    off)
        if [ "$BOOST_WAS" = 1 ]; then
            sudo -n /usr/local/sbin/cpu-boost off || { echo "run.sh: cannot turn CPU boost off; set JB_BOOST=keep" >&2; exit 1; }
            BOOST_SET=1
        fi ;;
    *) echo "run.sh: JB_BOOST is off or keep" >&2; exit 2 ;;
esac

rc=0
if want lexdb; then
    if [ ! -f "$W/lexdb.loaded" ] || [ ! -d "$W/lexdb" ]; then
        rm -rf "$W/lexdb" "$W/lexdb.loaded"
        mkdir -p "$W/lexdb"
        chattr +C "$W/lexdb" 2>/dev/null || true
        start_lexdb
        psql_admin "$LPORT" lexdb -c "CREATE USER $DBUSER SUPERUSER" 2>/dev/null || true
        psql_admin "$LPORT" lexdb -c "CREATE DATABASE $DBNAME"
        load_bluesky "$LPORT" lexdb "$W/lexdb"
        : > "$W/lexdb.loaded"
    else
        start_lexdb
    fi
    run_bench lexdb "$UNIT_L" "$LPORT" "" || rc=1
    stop lexdb
fi

if want pg1 || want pg4; then
    if [ ! -f "$W/pg.loaded" ] || [ ! -d "$W/pg" ]; then
        rm -rf "$W/pg" "$W/pg.loaded"
        mkdir -p "$W/pg"
        chattr +C "$W/pg" 2>/dev/null || true
        "$INITDB" -D "$W/pg" -U "$DBUSER" --auth=trust -E UTF8 --no-locale >/dev/null
        start_pg
        psql_admin "$PPORT" postgres -c "CREATE DATABASE $DBNAME"
        load_bluesky "$PPORT" pg "$W/pg"
        : > "$W/pg.loaded"
    else
        start_pg
    fi
    if want pg1; then run_bench pg1 "$UNIT_P" "$PPORT" "-c max_parallel_workers_per_gather=0" || rc=1; fi
    if want pg4; then run_bench pg4 "$UNIT_P" "$PPORT" "-c max_parallel_workers_per_gather=3 -c max_parallel_workers=3" || rc=1; fi
    stop pg
fi

python3 "$HERE/compare.py" "$OUT" "$SIZE" | tee "$OUT/summary.txt"
exit "$rc"
