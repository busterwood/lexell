#!/usr/bin/env bash
set -euo pipefail

ROOT="/home/chris/Work/lexell-lexjs-node"
cd "$ROOT"

LXLC="./lexell/compiler/out/lxlc"
LEXNODE="./lexjs/out/lexnode"
DIR="./lexjs/node/tests/phase4b"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Generating self-signed test cert for TLS/HTTPS ==="
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
  -days 1 -nodes -subj "/CN=127.0.0.1" 2>/dev/null

export TEST_CERT_PATH="$TMP/cert.pem"
export TEST_KEY_PATH="$TMP/key.pem"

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

echo "=== Phase 4B Differential Tests (lexnode vs host node $(node -v)) ==="
run_diff "01_dns_net_dgram" "$DIR/01_dns_net_dgram.mjs"
run_diff "02_http"          "$DIR/02_http.mjs"
run_diff "03_fetch"         "$DIR/03_fetch.mjs"
run_diff "04_tls_https"     "$DIR/04_tls_https.mjs"

echo "=== Testing CJS require() for bare + node: Phase 4B modules ==="
OUT_CJS="$(LXL_CHECK=1 "$LEXNODE" -e "
  const d = require('dns'); const d2 = require('node:dns');
  const dp = require('dns/promises'); const dp2 = require('node:dns/promises');
  const n = require('net'); const n2 = require('node:net');
  const g = require('dgram'); const g2 = require('node:dgram');
  const t = require('tls'); const t2 = require('node:tls');
  const h = require('http'); const h2 = require('node:http');
  const s = require('https'); const s2 = require('node:https');
  console.log([
    typeof d.lookup, d === d2,
    typeof dp.lookup, dp === dp2,
    typeof n.createServer, n === n2,
    typeof g.createSocket, g === g2,
    typeof t.createServer, t === t2,
    typeof h.createServer, h === h2,
    typeof s.createServer, s === s2,
    typeof globalThis.fetch, typeof globalThis.Headers, typeof globalThis.Request, typeof globalThis.Response
  ].join(','));
")"
WANT="function,true,function,true,function,true,function,true,function,true,function,true,function,true,function,function,function,function"
if [ "$OUT_CJS" = "$WANT" ]; then
    echo "PASS [CJS bare + node: Phase 4B modules + global Fetch]"
    PASS=$((PASS + 1))
else
    echo "FAIL [CJS Phase 4B modules]: got '$OUT_CJS'"
    FAIL=$((FAIL + 1))
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
if [ "$FAIL" -ne 0 ]; then exit 1; fi
