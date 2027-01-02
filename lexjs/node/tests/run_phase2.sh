#!/usr/bin/env bash
set -euo pipefail

ROOT="/home/chris/Work/lexell-lexjs-node"
cd "$ROOT"

LXLC="./lexell/compiler/out/lxlc"
LEXNODE="./lexjs/out/lexnode"
DIR="./lexjs/node/tests/phase2"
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

echo "=== Phase 2 Differential Tests (lexnode vs host node $(node -v)) ==="
run_diff "01_cjs_basics"       "$DIR/01_cjs_basics/main.js"
run_diff "02_circular"         "$DIR/02_circular/main.js"
run_diff "03_nm_cjs"           "$DIR/03_node_modules/main.js"
run_diff "03_nm_esm"           "$DIR/03_node_modules/main_esm.mjs"
run_diff "03_nm_esm_dir"       "$DIR/03_node_modules/esm-dir/app.js"
run_diff "04_interop_esm"      "$DIR/04_interop/entry.mjs"
run_diff "04_cjs_dyn_import"   "$DIR/04_interop/cjs_dyn.cjs"
run_diff "05_tla"              "$DIR/05_tla/main.mjs"
run_diff "05_tla_reject"       "$DIR/05_tla/tla_reject.mjs" 1
run_diff "06_node_module"      "$DIR/06_node_module/main.mjs"

echo "=== Testing --no-jit on Phase 2 key suites ==="
set +e
LXL_CHECK=1 "$LEXNODE" --no-jit "$DIR/02_circular/main.js" >"$TMP/nj_circ.out" 2>"$TMP/nj_circ.err"
NJ1=$?
node "$DIR/02_circular/main.js" >"$TMP/nd_circ.out" 2>/dev/null
LXL_CHECK=1 "$LEXNODE" --no-jit "$DIR/05_tla/main.mjs" >"$TMP/nj_tla.out" 2>"$TMP/nj_tla.err"
NJ2=$?
node "$DIR/05_tla/main.mjs" >"$TMP/nd_tla.out" 2>/dev/null
set -e
if [ "$NJ1" -eq 0 ] && diff -u "$TMP/nd_circ.out" "$TMP/nj_circ.out" >/dev/null; then
    echo "PASS [--no-jit 02_circular]"
    PASS=$((PASS + 1))
else
    echo "FAIL [--no-jit 02_circular] rc=$NJ1"
    cat "$TMP/nj_circ.err"
    FAIL=$((FAIL + 1))
fi
if [ "$NJ2" -eq 0 ] && diff -u "$TMP/nd_tla.out" "$TMP/nj_tla.out" >/dev/null; then
    echo "PASS [--no-jit 05_tla]"
    PASS=$((PASS + 1))
else
    echo "FAIL [--no-jit 05_tla] rc=$NJ2"
    cat "$TMP/nj_tla.err"
    FAIL=$((FAIL + 1))
fi

echo "=== Testing -e with require() bound to cwd ==="
OUT_EVAL="$(LXL_CHECK=1 "$LEXNODE" -e "console.log(require('./lexjs/node/tests/phase2/06_node_module/val.cjs').v)")"
if [ "$OUT_EVAL" = "777" ]; then
    echo "PASS [-e require('./...')]"
    PASS=$((PASS + 1))
else
    echo "FAIL [-e require]: got '$OUT_EVAL'"
    FAIL=$((FAIL + 1))
fi

echo "=== Testing --input-type overrides ==="
OUT_IT_MOD="$(LXL_CHECK=1 "$LEXNODE" --input-type=module -e "import { isBuiltin } from 'node:module'; console.log('mod=' + isBuiltin('events'))")"
OUT_IT_CJS="$(LXL_CHECK=1 "$LEXNODE" --input-type=commonjs -e "console.log('cjs=' + (typeof require) + ':' + (typeof require.resolve))")"
if [ "$OUT_IT_MOD" = "mod=true" ] && [ "$OUT_IT_CJS" = "cjs=function:function" ]; then
    echo "PASS [--input-type=module & --input-type=commonjs overrides]"
    PASS=$((PASS + 1))
else
    echo "FAIL [--input-type]: mod='$OUT_IT_MOD' cjs='$OUT_IT_CJS'"
    FAIL=$((FAIL + 1))
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
if [ "$FAIL" -ne 0 ]; then exit 1; fi
