#!/usr/bin/env bash
set -euo pipefail

ROOT="/home/chris/Work/lexell-lexjs-node"
cd "$ROOT"

EX_DIR="$ROOT/lexjs/node/examples"
LEXNODE="$ROOT/lexjs/out/lexnode"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

check_leaks() {
    local name="$1"
    local errfile="$2"
    if grep -qi "leak" "$errfile"; then
        echo "FAIL [$name]: LXL_CHECK leak detected:"
        cat "$errfile"
        return 1
    fi
    return 0
}

run_exact() {
    local name="$1"
    shift
    set +e
    timeout 20 node "$@" >"$TMP/n.out" 2>"$TMP/n.err"
    local nrc=$?
    timeout 20 env LXL_CHECK=1 "$LEXNODE" "$@" >"$TMP/l.out" 2>"$TMP/l.err"
    local lrc=$?
    set -e
    if [ "$nrc" -eq 0 ] && [ "$lrc" -eq 0 ] && diff -u "$TMP/n.out" "$TMP/l.out" >"$TMP/d.out" && check_leaks "$name" "$TMP/l.err"; then
        echo "PASS [$name] (identical stdout, zero leaks)"
        PASS=$((PASS + 1))
    else
        echo "FAIL [$name] (nrc=$nrc lrc=$lrc)"
        cat "$TMP/d.out" "$TMP/l.err" "$TMP/n.err" 2>/dev/null || true
        FAIL=$((FAIL + 1))
    fi
}

echo "=== lexnode Examples: lexnode (LXL_CHECK=1) vs node $(node -v) ==="
run_exact "01_http_rest_api"            "$EX_DIR/01_http_rest_api.mjs"
run_exact "02_cli_file_hasher"          "$EX_DIR/02_cli_file_hasher.mjs"
run_exact "03_tcp_chat_server"          "$EX_DIR/03_tcp_chat_server.mjs"
run_exact "04_mixed_cjs_esm_cli"        "$EX_DIR/04_mixed_cjs_esm_test/cli.mjs"

# node:test reporter formatting/timing differs between lexnode and Node v26, so check exit code 0 + zero leaks
set +e
timeout 20 node "$EX_DIR/04_mixed_cjs_esm_test/test.mjs" >"$TMP/n_t.out" 2>"$TMP/n_t.err"
nrc=$?
timeout 20 env LXL_CHECK=1 "$LEXNODE" "$EX_DIR/04_mixed_cjs_esm_test/test.mjs" >"$TMP/l_t.out" 2>"$TMP/l_t.err"
lrc=$?
set -e
if [ "$nrc" -eq 0 ] && [ "$lrc" -eq 0 ] && check_leaks "04_mixed_cjs_esm_test" "$TMP/l_t.err"; then
    echo "PASS [04_mixed_cjs_esm_test] (both exit 0, zero leaks)"
    PASS=$((PASS + 1))
else
    echo "FAIL [04_mixed_cjs_esm_test] (nrc=$nrc lrc=$lrc)"
    cat "$TMP/l_t.out" "$TMP/l_t.err" "$TMP/n_t.out" "$TMP/n_t.err" 2>/dev/null || true
    FAIL=$((FAIL + 1))
fi

run_exact "05_webcrypto_https_pipeline" "$EX_DIR/05_webcrypto_https_pipeline.mjs"

echo "=== Summary: $PASS passed, $FAIL failed ==="
if [ "$FAIL" -ne 0 ]; then exit 1; fi
