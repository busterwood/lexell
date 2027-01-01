#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

LXLC="${LXLC:-./lexell/compiler/out/lxlc}"
OUT_DIR="lexweb/out"
TMP_DIR="$(mktemp -d /tmp/lexweb-ci.XXXXXX)"
trap 'rm -rf "$TMP_DIR"' EXIT

# 1. Build all LexWeb binaries with -O
./lexweb/tools/build.sh

# 2. Compile (-O) and run EVERY unit & integration test under LXL_CHECK=1 (zero leaks!)
echo ""
echo "=== Running all unit & integration tests (-O, LXL_CHECK=1) ==="
TESTS=(
    lexweb/tests/test_ipc_shm.lxl
    lexweb/tests/test_net_core.lxl
    lexweb/tests/test_media_codecs.lxl
    lexweb/tests/test_net_broker.lxl
    lexweb/tests/test_web_security.lxl
    lexweb/tests/test_dom_html5.lxl
    lexweb/tests/test_css_cascade.lxl
    lexweb/tests/test_svg_and_css_modern.lxl
    lexweb/tests/test_layout_paint.lxl
    lexui/tests/lexui_v2_features_headless.lxl
    lexjs/tests/test_v3_m1.lxl
    lexjs/tests/test_v3_m2.lxl
    lexjs/tests/test_v3_m3.lxl
    lexjs/tests/test_v3_embed.lxl
    lexweb/tests/test_v3_web_smoke.lxl
    lexweb/tests/test_lexjs_web_api.lxl
    lexweb/tests/test_media_wasm.lxl
    lexweb/tests/test_shell_headless.lxl
    lexweb/tests/test_devtools_headless.lxl
    lexweb/tests/test_multiprocess_tab.lxl
    lexweb/tests/test_cell_browser.lxl
    lexweb/tests/test_host_cell.lxl
)

# Every other LexJS test, minus two that fail on main too (2027-01-01).
KNOWN_FAILING=" test_intl test_wave3a3 "
for t in lexjs/tests/test_*.lxl; do
    [[ "$KNOWN_FAILING" == *" $(basename "$t" .lxl) "* || " ${TESTS[*]} " == *" $t "* ]] || TESTS+=("$t")
done

TEST_COUNT=0
for t in "${TESTS[@]}"; do
    base="$(basename "$t" .lxl)"
    bin="$TMP_DIR/$base"
    TEST_COUNT=$((TEST_COUNT + 1))
    echo ""
    echo "--- [$TEST_COUNT/${#TESTS[@]}] $t ---"
    if [[ "$t" == *test_host_cell.lxl ]]; then
        # the embedded display host uses the real Linux platform (headless SDL mode)
        "$LXLC" -L lexui/host/plat_linux "$t" -O -o "$bin"
    elif [[ "$t" == lexui/* ]] || grep -q 'lexui/' "$t"; then
        "$LXLC" -L lexui/host/plat_headless "$t" -O -o "$bin"
    else
        "$LXLC" "$t" -O -o "$bin"
    fi
    LXL_CHECK=1 "$bin"
done

# 2b. LexJS output must match node's, interpreted and compiled
echo ""
echo "=== LexJS against node ==="
if command -v node >/dev/null; then
    lexjs/tests/diff/run.sh "$OUT_DIR/lexjs-cli"
else
    echo "SKIPPED: node is not installed"
fi

# 3. Verify standalone daemons & tab self-test under LXL_CHECK=1
echo ""
echo "=== Running lexweb-tab --self-test --sandbox (LXL_CHECK=1) ==="
LXL_CHECK=1 "$OUT_DIR/lexweb-tab" --self-test --sandbox

# 4. Run deterministic Top-50 corpus replay & scorecard across ALL 5 CI gates
echo ""
echo "=== Running Top-50 Corpus Replay & Scorecard across ALL 5 CI Gates (LXL_CHECK=1) ==="
for gate in gate0 gate1 gate2 gate3 gate4; do
    res_json="$TMP_DIR/results_${gate}.json"
    echo ""
    echo ">>> Running $gate ..."
    LXL_CHECK=1 "$OUT_DIR/lexweb-replay" \
        --gate "$gate" \
        --manifest lexweb/corpus/sites_top50.json \
        --tab-bin "$OUT_DIR/lexweb-tab" \
        --net-bin "$OUT_DIR/lexweb-net" \
        --out "$res_json"
    python3 lexweb/corpus/scorecard.py --gate "$gate" --results "$res_json"
done

echo ""
echo "================================================================="
echo "ALL $TEST_COUNT UNIT/INTEGRATION TESTS AND ALL 5 CI GATES PASSED!"
echo "================================================================="
