#!/usr/bin/env bash
set -euo pipefail

ROOT="/home/chris/Work/lexell-lexjs-node"
cd "$ROOT"

LXLC="./lexell/compiler/out/lxlc"
LEXNODE="./lexjs/out/lexnode"
DIR="./lexjs/node/tests/phase4a"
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

echo "=== Phase 4A Differential Tests (lexnode vs host node $(node -v)) ==="
run_diff "01_crypto"         "$DIR/01_crypto.mjs"
run_diff "02_zlib"           "$DIR/02_zlib.mjs"
run_diff "03_child_process"  "$DIR/03_child_process.mjs"
run_diff "04_epoll_fswatch"  "$DIR/04_epoll_fswatch.mjs"

echo "=== Testing CJS require() for bare + node: Phase 4A modules ==="
OUT_CJS="$(LXL_CHECK=1 "$LEXNODE" -e "
  const c = require('crypto');
  const c2 = require('node:crypto');
  const z = require('zlib');
  const z2 = require('node:zlib');
  const p = require('child_process');
  const p2 = require('node:child_process');
  console.log([typeof c.createHash, c === c2, typeof z.gzipSync, z === z2, typeof p.spawn, p === p2, typeof globalThis.crypto.subtle.digest].join(','));
")"
if [ "$OUT_CJS" = "function,true,function,true,function,true,function" ]; then
    echo "PASS [CJS bare + node: Phase 4A modules]"
    PASS=$((PASS + 1))
else
    echo "FAIL [CJS Phase 4A modules]: got '$OUT_CJS'"
    FAIL=$((FAIL + 1))
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
if [ "$FAIL" -ne 0 ]; then exit 1; fi
