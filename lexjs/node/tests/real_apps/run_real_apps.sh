#!/usr/bin/env bash
set -euo pipefail

ROOT="/home/chris/Work/lexell-lexjs-node"
cd "$ROOT"

DIR="$ROOT/lexjs/node/tests/real_apps"
LEXNODE="$ROOT/lexjs/out/lexnode"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

if [ ! -d "$DIR/node_modules/typescript" ] || [ ! -d "$DIR/node_modules/express" ] || [ ! -d "$DIR/node_modules/marked" ] || [ ! -d "$DIR/node_modules/acorn" ] || [ ! -d "$DIR/node_modules/prettier" ] || [ ! -d "$DIR/node_modules/eslint" ] || [ ! -d "$DIR/node_modules/@babel/core" ] || [ ! -d "$DIR/node_modules/terser" ] || [ ! -d "$DIR/node_modules/koa" ] || [ ! -d "$DIR/node_modules/zod" ] || [ ! -d "$DIR/node_modules/yaml" ]; then
    echo "=== Installing npm packages in real_apps/ ==="
    (cd "$DIR" && npm install --no-audit --no-fund)
fi

PASS=0
FAIL=0

now_ms() {
    python3 -c 'import time; print(int(time.perf_counter() * 1000))'
}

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

echo "=== Real-World Unmodified Node.js Apps: lexnode vs node $(node -v) ==="
printf "%-24s %-10s %-10s %-10s %s\n" "APP" "NODE" "LEXNODE" "RATIO" "RESULT"
printf "%-24s %-10s %-10s %-10s %s\n" "------------------------" "----------" "----------" "----------" "------"

# 1a. TypeScript Compiler (tsc CLI multi-file compile)
cd "$DIR"
t0=$(now_ms); set +e; timeout 30 node node_modules/typescript/bin/tsc -p ts_project/tsconfig.json --outDir "$TMP/node_tsc" --lib ES2022 >"$TMP/n_tsc.out" 2>"$TMP/n_tsc.err"; nrc=$?; set -e; nms=$(( $(now_ms) - t0 ))
t0=$(now_ms); set +e; timeout 30 env LXL_CHECK=1 "$LEXNODE" node_modules/typescript/bin/tsc -p ts_project/tsconfig.json --outDir "$TMP/lex_tsc" --lib ES2022 >"$TMP/l_tsc.out" 2>"$TMP/l_tsc.err"; lrc=$?; set -e; lms=$(( $(now_ms) - t0 ))
ratio=$(python3 -c "print(f'{$lms/max(1,$nms):.2f}x')")
if [ "$nrc" -eq 0 ] && [ "$lrc" -eq 0 ] && diff -ru "$TMP/node_tsc" "$TMP/lex_tsc" >"$TMP/d_tsc" && check_leaks "tsc_compile" "$TMP/l_tsc.err"; then
    printf "%-24s %7dms %7dms %9s  PASS (identical .js)\n" "typescript (tsc)" "$nms" "$lms" "$ratio"
    PASS=$((PASS + 1))
else
    printf "%-24s %7dms %7dms %9s  FAIL (nrc=%d lrc=%d)\n" "typescript (tsc)" "$nms" "$lms" "$ratio" "$nrc" "$lrc"
    cat "$TMP/d_tsc" "$TMP/l_tsc.err" 2>/dev/null || true
    FAIL=$((FAIL + 1))
fi

# 1b. TypeScript Compiler (tsc CLI type error diagnostics)
t0=$(now_ms); set +e; timeout 30 node node_modules/typescript/bin/tsc --noEmit --strict --lib ES2022 ts_project/type_error.ts >"$TMP/n_tserr.out" 2>&1; nrc=$?; set -e; nms=$(( $(now_ms) - t0 ))
t0=$(now_ms); set +e; timeout 30 env LXL_CHECK=1 "$LEXNODE" node_modules/typescript/bin/tsc --noEmit --strict --lib ES2022 ts_project/type_error.ts >"$TMP/l_tserr.out" 2>"$TMP/l_tserr.err"; lrc=$?; set -e; lms=$(( $(now_ms) - t0 ))
ratio=$(python3 -c "print(f'{$lms/max(1,$nms):.2f}x')")
if [ "$nrc" -eq 2 ] && [ "$lrc" -eq 2 ] && diff -u "$TMP/n_tserr.out" "$TMP/l_tserr.out" >"$TMP/d_tserr" && check_leaks "tsc_diag" "$TMP/l_tserr.err"; then
    printf "%-24s %7dms %7dms %9s  PASS (identical diag)\n" "typescript (type err)" "$nms" "$lms" "$ratio"
    PASS=$((PASS + 1))
else
    printf "%-24s %7dms %7dms %9s  FAIL (nrc=%d lrc=%d)\n" "typescript (type err)" "$nms" "$lms" "$ratio" "$nrc" "$lrc"
    cat "$TMP/d_tserr" "$TMP/l_tserr.err" 2>/dev/null || true
    FAIL=$((FAIL + 1))
fi

# 2. Express.js 4.x live HTTP server + middleware + fetch
t0=$(now_ms); set +e; timeout 20 node app_express.cjs >"$TMP/n_exp.out" 2>"$TMP/n_exp.err"; nrc=$?; set -e; nms=$(( $(now_ms) - t0 ))
t0=$(now_ms); set +e; timeout 20 env LXL_CHECK=1 "$LEXNODE" app_express.cjs >"$TMP/l_exp.out" 2>"$TMP/l_exp.err"; lrc=$?; set -e; lms=$(( $(now_ms) - t0 ))
ratio=$(python3 -c "print(f'{$lms/max(1,$nms):.2f}x')")
if [ "$nrc" -eq 0 ] && [ "$lrc" -eq 0 ] && diff -u "$TMP/n_exp.out" "$TMP/l_exp.out" >"$TMP/d_exp" && check_leaks "express" "$TMP/l_exp.err"; then
    printf "%-24s %7dms %7dms %9s  PASS (exact match)\n" "express (4.x)" "$nms" "$lms" "$ratio"
    PASS=$((PASS + 1))
else
    printf "%-24s %7dms %7dms %9s  FAIL (nrc=%d lrc=%d)\n" "express (4.x)" "$nms" "$lms" "$ratio" "$nrc" "$lrc"
    cat "$TMP/d_exp" "$TMP/l_exp.err" 2>/dev/null || true
    FAIL=$((FAIL + 1))
fi

# 3. Marked (Markdown -> HTML compiler, byte-for-byte SHA-256)
t0=$(now_ms); set +e; timeout 20 node run_marked.mjs "$TMP/n_mk" >"$TMP/n_mk.out" 2>"$TMP/n_mk.err"; nrc=$?; set -e; nms=$(( $(now_ms) - t0 ))
t0=$(now_ms); set +e; timeout 20 env LXL_CHECK=1 "$LEXNODE" run_marked.mjs "$TMP/l_mk" >"$TMP/l_mk.out" 2>"$TMP/l_mk.err"; lrc=$?; set -e; lms=$(( $(now_ms) - t0 ))
ratio=$(python3 -c "print(f'{$lms/max(1,$nms):.2f}x')")
if [ "$nrc" -eq 0 ] && [ "$lrc" -eq 0 ] && diff -u "$TMP/n_mk.out" "$TMP/l_mk.out" >"$TMP/d_mk" && diff -ru "$TMP/n_mk" "$TMP/l_mk" >>"$TMP/d_mk" && check_leaks "marked" "$TMP/l_mk.err"; then
    printf "%-24s %7dms %7dms %9s  PASS (SHA-256 match)\n" "marked (15.x)" "$nms" "$lms" "$ratio"
    PASS=$((PASS + 1))
else
    printf "%-24s %7dms %7dms %9s  FAIL (nrc=%d lrc=%d)\n" "marked (15.x)" "$nms" "$lms" "$ratio" "$nrc" "$lrc"
    cat "$TMP/d_mk" "$TMP/l_mk.err" 2>/dev/null || true
    FAIL=$((FAIL + 1))
fi

# 4. Acorn (JS parser, 45,399 ESTree AST nodes)
t0=$(now_ms); set +e; timeout 20 node run_acorn.mjs >"$TMP/n_ac.out" 2>"$TMP/n_ac.err"; nrc=$?; set -e; nms=$(( $(now_ms) - t0 ))
t0=$(now_ms); set +e; timeout 20 env LXL_CHECK=1 "$LEXNODE" run_acorn.mjs >"$TMP/l_ac.out" 2>"$TMP/l_ac.err"; lrc=$?; set -e; lms=$(( $(now_ms) - t0 ))
ratio=$(python3 -c "print(f'{$lms/max(1,$nms):.2f}x')")
if [ "$nrc" -eq 0 ] && [ "$lrc" -eq 0 ] && diff -u "$TMP/n_ac.out" "$TMP/l_ac.out" >"$TMP/d_ac" && check_leaks "acorn" "$TMP/l_ac.err"; then
    printf "%-24s %7dms %7dms %9s  PASS (AST match)\n" "acorn (8.x)" "$nms" "$lms" "$ratio"
    PASS=$((PASS + 1))
else
    printf "%-24s %7dms %7dms %9s  FAIL (nrc=%d lrc=%d)\n" "acorn (8.x)" "$nms" "$lms" "$ratio" "$nrc" "$lrc"
    cat "$TMP/d_ac" "$TMP/l_ac.err" 2>/dev/null || true
    FAIL=$((FAIL + 1))
fi

# 5. Prettier (JS, TS, JSON, CSS, Markdown formatting, byte-for-byte SHA-256)
t0=$(now_ms); set +e; timeout 30 node run_prettier.mjs "$TMP/n_pt" >"$TMP/n_pt.out" 2>"$TMP/n_pt.err"; nrc=$?; set -e; nms=$(( $(now_ms) - t0 ))
t0=$(now_ms); set +e; timeout 30 env LXL_CHECK=1 "$LEXNODE" run_prettier.mjs "$TMP/l_pt" >"$TMP/l_pt.out" 2>"$TMP/l_pt.err"; lrc=$?; set -e; lms=$(( $(now_ms) - t0 ))
ratio=$(python3 -c "print(f'{$lms/max(1,$nms):.2f}x')")
if [ "$nrc" -eq 0 ] && [ "$lrc" -eq 0 ] && diff -u "$TMP/n_pt.out" "$TMP/l_pt.out" >"$TMP/d_pt" && diff -ru "$TMP/n_pt" "$TMP/l_pt" >>"$TMP/d_pt" && check_leaks "prettier" "$TMP/l_pt.err"; then
    printf "%-24s %7dms %7dms %9s  PASS (SHA-256 5/5)\n" "prettier (3.x)" "$nms" "$lms" "$ratio"
    PASS=$((PASS + 1))
else
    printf "%-24s %7dms %7dms %9s  FAIL (nrc=%d lrc=%d)\n" "prettier (3.x)" "$nms" "$lms" "$ratio" "$nrc" "$lrc"
    cat "$TMP/d_pt" "$TMP/l_pt.err" 2>/dev/null || true
    FAIL=$((FAIL + 1))
fi

# 6. ESLint (flat config lint diagnostics + autofix)
t0=$(now_ms); set +e; timeout 30 node run_eslint.mjs >"$TMP/n_es.out" 2>"$TMP/n_es.err"; nrc=$?; set -e; nms=$(( $(now_ms) - t0 ))
t0=$(now_ms); set +e; timeout 30 env LXL_CHECK=1 "$LEXNODE" run_eslint.mjs >"$TMP/l_es.out" 2>"$TMP/l_es.err"; lrc=$?; set -e; lms=$(( $(now_ms) - t0 ))
ratio=$(python3 -c "print(f'{$lms/max(1,$nms):.2f}x')")
if [ "$nrc" -eq 0 ] && [ "$lrc" -eq 0 ] && diff -u "$TMP/n_es.out" "$TMP/l_es.out" >"$TMP/d_es" && check_leaks "eslint" "$TMP/l_es.err"; then
    printf "%-24s %7dms %7dms %9s  PASS (diag + autofix)\n" "eslint (10.x)" "$nms" "$lms" "$ratio"
    PASS=$((PASS + 1))
else
    printf "%-24s %7dms %7dms %9s  FAIL (nrc=%d lrc=%d)\n" "eslint (10.x)" "$nms" "$lms" "$ratio" "$nrc" "$lrc"
    cat "$TMP/d_es" "$TMP/l_es.err" 2>/dev/null || true
    FAIL=$((FAIL + 1))
fi

# 7. Babel (@babel/core + @babel/preset-env ES2022+ -> ES5 + execute)
t0=$(now_ms); set +e; timeout 30 node run_babel.mjs >"$TMP/n_bb.out" 2>"$TMP/n_bb.err"; nrc=$?; set -e; nms=$(( $(now_ms) - t0 ))
t0=$(now_ms); set +e; timeout 30 env LXL_CHECK=1 "$LEXNODE" run_babel.mjs >"$TMP/l_bb.out" 2>"$TMP/l_bb.err"; lrc=$?; set -e; lms=$(( $(now_ms) - t0 ))
ratio=$(python3 -c "print(f'{$lms/max(1,$nms):.2f}x')")
if [ "$nrc" -eq 0 ] && [ "$lrc" -eq 0 ] && diff -u "$TMP/n_bb.out" "$TMP/l_bb.out" >"$TMP/d_bb" && check_leaks "babel" "$TMP/l_bb.err"; then
    printf "%-24s %7dms %7dms %9s  PASS (ES5 + exec)\n" "babel (8.x + env)" "$nms" "$lms" "$ratio"
    PASS=$((PASS + 1))
else
    printf "%-24s %7dms %7dms %9s  FAIL (nrc=%d lrc=%d)\n" "babel (8.x + env)" "$nms" "$lms" "$ratio" "$nrc" "$lrc"
    cat "$TMP/d_bb" "$TMP/l_bb.err" 2>/dev/null || true
    FAIL=$((FAIL + 1))
fi

# 8. Terser (minify & mangle marked.umd.js, byte-for-byte SHA-256)
t0=$(now_ms); set +e; timeout 30 node run_terser.mjs >"$TMP/n_tr.out" 2>"$TMP/n_tr.err"; nrc=$?; set -e; nms=$(( $(now_ms) - t0 ))
t0=$(now_ms); set +e; timeout 30 env LXL_CHECK=1 "$LEXNODE" run_terser.mjs >"$TMP/l_tr.out" 2>"$TMP/l_tr.err"; lrc=$?; set -e; lms=$(( $(now_ms) - t0 ))
ratio=$(python3 -c "print(f'{$lms/max(1,$nms):.2f}x')")
if [ "$nrc" -eq 0 ] && [ "$lrc" -eq 0 ] && diff -u "$TMP/n_tr.out" "$TMP/l_tr.out" >"$TMP/d_tr" && check_leaks "terser" "$TMP/l_tr.err"; then
    printf "%-24s %7dms %7dms %9s  PASS (SHA-256 match)\n" "terser (5.x)" "$nms" "$lms" "$ratio"
    PASS=$((PASS + 1))
else
    printf "%-24s %7dms %7dms %9s  FAIL (nrc=%d lrc=%d)\n" "terser (5.x)" "$nms" "$lms" "$ratio" "$nrc" "$lrc"
    cat "$TMP/d_tr" "$TMP/l_tr.err" 2>/dev/null || true
    FAIL=$((FAIL + 1))
fi

# 9. Web Stack (Koa 3 + Zod 4 + YAML 2 + AsyncLocalStorage + fetch)
t0=$(now_ms); set +e; timeout 20 node run_web_stack.mjs >"$TMP/n_ws.out" 2>"$TMP/n_ws.err"; nrc=$?; set -e; nms=$(( $(now_ms) - t0 ))
t0=$(now_ms); set +e; timeout 20 env LXL_CHECK=1 "$LEXNODE" run_web_stack.mjs >"$TMP/l_ws.out" 2>"$TMP/l_ws.err"; lrc=$?; set -e; lms=$(( $(now_ms) - t0 ))
ratio=$(python3 -c "print(f'{$lms/max(1,$nms):.2f}x')")
if [ "$nrc" -eq 0 ] && [ "$lrc" -eq 0 ] && diff -u "$TMP/n_ws.out" "$TMP/l_ws.out" >"$TMP/d_ws" && check_leaks "web_stack" "$TMP/l_ws.err"; then
    printf "%-24s %7dms %7dms %9s  PASS (exact match)\n" "koa+zod+yaml+ALS" "$nms" "$lms" "$ratio"
    PASS=$((PASS + 1))
else
    printf "%-24s %7dms %7dms %9s  FAIL (nrc=%d lrc=%d)\n" "koa+zod+yaml+ALS" "$nms" "$lms" "$ratio" "$nrc" "$lrc"
    cat "$TMP/d_ws" "$TMP/l_ws.err" 2>/dev/null || true
    FAIL=$((FAIL + 1))
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
if [ "$FAIL" -ne 0 ]; then exit 1; fi
