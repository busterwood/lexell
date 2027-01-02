#!/usr/bin/env bash
set -euo pipefail

ROOT="/home/chris/Work/lexell-lexjs-node"
cd "$ROOT"

LXLC="./lexell/compiler/out/lxlc"
LEXNODE="./lexjs/out/lexnode"
DIR="./lexjs/node/tests/phase6"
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
    timeout 20 node "$file" >"$TMP/node.out" 2>"$TMP/node.err"
    local nrc=$?
    timeout 20 env LXL_CHECK=1 "$LEXNODE" "$file" >"$TMP/lex.out" 2>"$TMP/lex.err"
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
        echo "  node.err:"
        cat "$TMP/node.err"
        FAIL=$((FAIL + 1))
    fi
}

echo "=== Phase 6 (Wave A) Differential Tests (lexnode vs host node $(node -v)) ==="
run_diff "01_vm"                       "$DIR/01_vm.mjs"
run_diff "02_async_hooks_perf_v8_dc"   "$DIR/02_async_hooks_perf_v8_dc.mjs"
run_diff "03_webstreams_blob_formdata" "$DIR/03_webstreams_blob_formdata.mjs"
run_diff "04_fork_ipc"                 "$DIR/04_fork_ipc.mjs"
run_diff "05_fs_crypto_util_ext"       "$DIR/05_fs_crypto_util_ext.mjs"

echo "=== Testing CJS require() for bare + node: Wave A modules ==="
OUT_CJS="$(LXL_CHECK=1 "$LEXNODE" -e "
  const vm = require('vm'); const vm2 = require('node:vm');
  const ah = require('async_hooks'); const ah2 = require('node:async_hooks');
  const ph = require('perf_hooks'); const ph2 = require('node:perf_hooks');
  const v8 = require('v8'); const v82 = require('node:v8');
  const dc = require('diagnostics_channel'); const dc2 = require('node:diagnostics_channel');
  const sw = require('stream/web'); const sw2 = require('node:stream/web');
  console.log([
    typeof vm.runInNewContext, vm === vm2,
    typeof ah.AsyncLocalStorage, ah === ah2,
    typeof ph.PerformanceObserver, ph === ph2,
    typeof v8.serialize, v8 === v82,
    typeof dc.channel, dc === dc2,
    typeof sw.ReadableStream, sw === sw2,
    typeof globalThis.ReadableStream, typeof globalThis.WritableStream, typeof globalThis.TransformStream,
    typeof globalThis.Blob, typeof globalThis.File, typeof globalThis.FormData
  ].join(','));
")"
WANT="function,true,function,true,function,true,function,true,function,true,function,true,function,function,function,function,function,function"
if [ "$OUT_CJS" = "$WANT" ]; then
    echo "PASS [CJS bare + node: Wave A modules + global WebStreams/Blob/File/FormData]"
    PASS=$((PASS + 1))
else
    echo "FAIL [CJS Wave A modules]: got '$OUT_CJS'"
    FAIL=$((FAIL + 1))
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
if [ "$FAIL" -ne 0 ]; then exit 1; fi
