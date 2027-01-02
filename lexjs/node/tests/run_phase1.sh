#!/usr/bin/env bash
set -euo pipefail

ROOT="/home/chris/Work/lexell-lexjs-node"
cd "$ROOT"

LXLC="./lexell/compiler/out/lxlc"
LEXNODE="./lexjs/out/lexnode"
DIR="./lexjs/node/tests/phase1"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Building lexnode ==="
"$LXLC" -O -o "$LEXNODE" lexjs/cli/lexnode.lxl

PASS=0
FAIL=0

run_diff() {
    local name="$1"
    local file="$2"
    local extra="${3:-}"
    local want_rc="${4:-0}"

    set +e
    node "$file" $extra >"$TMP/node.out" 2>"$TMP/node.err"
    local nrc=$?
    LXL_CHECK=1 "$LEXNODE" "$file" $extra >"$TMP/lex.out" 2>"$TMP/lex.err"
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
    # Check stderr for leak reports from LXL_CHECK=1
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

echo "=== Differential Tests (lexnode vs host node $(node -v)) ==="
run_diff "01_event_loop"    "$DIR/01_event_loop.js"
run_diff "02_buffer"        "$DIR/02_buffer.js"
run_diff "03_process"       "$DIR/03_process.js" "alpha beta"
run_diff "04_events"        "$DIR/04_events.mjs"
run_diff "05_console"       "$DIR/05_console.js"
run_diff "06_webglobals"    "$DIR/06_webglobals.js"
run_diff "07_exit_in_try"   "$DIR/07_exit_in_try.js" "" 3
run_diff "08_gc_stress"     "$DIR/08_gc_stress.mjs"

# Also check stderr split specifically for 05_console
echo "=== Checking 05_console stderr routing & circular/time ==="
set +e
LXL_CHECK=1 "$LEXNODE" "$DIR/05_console.js" >/dev/null 2>"$TMP/con.err"
set -e
for needle in "warn-msg" "error-msg" "assert-msg"; do
    if ! grep -q "$needle" "$TMP/con.err"; then
        echo "FAIL [05_console stderr]: missing '$needle'"
        cat "$TMP/con.err"
        FAIL=$((FAIL + 1))
    fi
done
OUT_CIRC="$(LXL_CHECK=1 "$LEXNODE" -e "const c = { a: 1 }; c.self = c; console.log(c); console.time('t'); console.timeEnd('t'); let cap = ''; const f = { write(s) { cap += s; } }; new console.Console(f, f).log('custom-%d', 7); console.log('captured=' + cap.trim());")"
echo "$OUT_CIRC" | grep -q "\[Circular\]"
echo "$OUT_CIRC" | grep -q "t: .*ms"
echo "$OUT_CIRC" | grep -q "captured=custom-7"
echo "PASS [05_console stderr split + circular + time/timeEnd + Console ctor]"

# Also check --no-jit on key suites
echo "=== Testing --no-jit mode ==="
set +e
LXL_CHECK=1 "$LEXNODE" --no-jit "$DIR/07_exit_in_try.js" >"$TMP/nj_exit.out" 2>"$TMP/nj_exit.err"
NJ_RC=$?
set -e
if [ "$NJ_RC" -ne 3 ] || [ "$(cat "$TMP/nj_exit.out")" != "exit-event:3" ]; then
    echo "FAIL [--no-jit 07_exit_in_try]: rc=$NJ_RC out=$(cat "$TMP/nj_exit.out")"
    FAIL=$((FAIL + 1))
else
    echo "PASS [--no-jit 07_exit_in_try] (rc=$NJ_RC)"
    PASS=$((PASS + 1))
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
if [ "$FAIL" -ne 0 ]; then exit 1; fi
