#!/usr/bin/env bash
set -euo pipefail

ROOT="/home/chris/Work/lexell-lexjs-node"
cd "$ROOT"

LXLC="./lexell/compiler/out/lxlc"
LEXNODE="./lexjs/out/lexnode"
DIR="./lexjs/node/tests/phase3"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Building lexnode ==="
"$LXLC" -O -o "$LEXNODE" lexjs/cli/lexnode.lxl

PASS=0
FAIL=0

run_diff() {
    local name="$1"
    local file="$2"
    local want_rc="${3:-0}"

    set +e
    node "$file" >"$TMP/node.out" 2>"$TMP/node.err"
    local nrc=$?
    LXL_CHECK=1 "$LEXNODE" "$file" >"$TMP/lex.out" 2>"$TMP/lex.err"
    local lrc=$?
    set -e

    local ok=1
    if [ "$lrc" -ne "$want_rc" ] || [ "$nrc" -ne "$want_rc" ]; then
        echo "FAIL [$name]: exit code lex=$lrc node=$nrc want=$want_rc"
        ok=0
    fi
    if ! diff -u "$TMP/node.out" "$TMP/lex.out" >"$TMP/diff.out"; then
        echo "FAIL [$name]: stdout mismatch:"
        cat "$TMP/diff.out"
        ok=0
    fi
    if grep -qi "leak" "$TMP/lex.err"; then
        echo "FAIL [$name]: LXL_CHECK leak detected:"
        cat "$TMP/lex.err"
        ok=0
    fi
    if [ "$ok" -eq 1 ]; then
        echo "PASS [$name] (rc=$lrc, stdout exact match, zero leaks)"
        PASS=$((PASS + 1))
    else
        echo "  lex.err:"
        cat "$TMP/lex.err"
        FAIL=$((FAIL + 1))
    fi
}

echo "=== Phase 3 Differential Tests (lexnode vs host node $(node -v)) ==="
run_diff "01_path"               "$DIR/01_path.mjs"
run_diff "02_fs_sync"            "$DIR/02_fs_sync.mjs"
run_diff "03_fs_async_watch"     "$DIR/03_fs_async_watch.mjs"
run_diff "04_stream"             "$DIR/04_stream.mjs"
run_diff "05_os_util_qs_url_sd"  "$DIR/05_os_util_qs_url_sd.mjs"
run_diff "06_assert"             "$DIR/06_assert.mjs"

echo "=== Testing CJS require() for bare + node: subpaths ==="
OUT_CJS="$(LXL_CHECK=1 "$LEXNODE" -e "
  const p = require('path');
  const p2 = require('node:path/win32');
  const f = require('fs');
  const fp = require('fs/promises');
  const sp = require('stream/promises');
  const a = require('assert/strict');
  const o = require('os');
  const u = require('util');
  const qs = require('querystring');
  const sd = require('string_decoder');
  console.log([typeof p.join, p2.sep, typeof f.readFileSync, typeof fp.readFile, typeof sp.pipeline, typeof a.strictEqual, typeof o.platform, typeof u.parseArgs, typeof qs.parse, typeof sd.StringDecoder].join(','));
")"
if [ "$OUT_CJS" = "function,\,function,function,function,function,function,function,function,function" ]; then
    echo "PASS [CJS bare + node: subpaths]"
    PASS=$((PASS + 1))
else
    echo "FAIL [CJS subpaths]: got '$OUT_CJS'"
    FAIL=$((FAIL + 1))
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
if [ "$FAIL" -ne 0 ]; then exit 1; fi
