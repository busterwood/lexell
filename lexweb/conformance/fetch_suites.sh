#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITES_DIR="${SCRIPT_DIR}/suites"
mkdir -p "${SUITES_DIR}"

fetch_html5lib() {
    local dst="${SUITES_DIR}/html5lib-tests"
    # Pin to the last commit that includes tree-construction/*.dat (before move to WPT).
    local rev="9329e64694e7835d0dcff9811e22856ef6ad16f9"
    if [ -d "${dst}/.git" ] && [ -d "${dst}/tree-construction" ]; then
        echo "[fetch_suites] html5lib-tests already present at ${dst}"
    else
        echo "[fetch_suites] Fetching html5lib-tests (rev ${rev})..."
        rm -rf "${dst}"
        mkdir -p "${dst}"
        git -C "${dst}" init -q
        git -C "${dst}" remote add origin https://github.com/html5lib/html5lib-tests.git
        git -C "${dst}" fetch --depth 1 origin "${rev}"
        git -C "${dst}" checkout -q FETCH_HEAD
    fi
}

fetch_test262() {
    local dst="${SUITES_DIR}/test262"
    if [ -d "${dst}/.git" ]; then
        echo "[fetch_suites] test262 already present at ${dst}; updating sparse-checkout..."
    else
        echo "[fetch_suites] Sparse-cloning tc39/test262..."
        git clone --depth 1 --filter=blob:none --sparse https://github.com/tc39/test262.git "${dst}"
    fi
    git -C "${dst}" sparse-checkout set \
        harness \
        test/language/types \
        test/language/expressions/addition \
        test/language/expressions/assignment \
        test/language/expressions/call \
        test/language/expressions/class \
        test/language/expressions/coalesce \
        test/language/expressions/conditional \
        test/language/expressions/destructuring \
        test/language/expressions/equality \
        test/language/expressions/logical-and \
        test/language/expressions/logical-or \
        test/language/expressions/optional-chaining \
        test/language/expressions/spread \
        test/language/expressions/template-literal \
        test/language/statements/for-of \
        test/language/statements/let \
        test/language/statements/const \
        test/language/statements/try \
        test/language/statements/class \
        test/language/statements/switch \
        test/language/statements/generators \
        test/language/statements/async-function \
        test/built-ins/Array/prototype \
        test/built-ins/Object \
        test/built-ins/String/prototype \
        test/built-ins/Map \
        test/built-ins/Set \
        test/built-ins/Promise \
        test/built-ins/JSON \
        test/built-ins/Proxy
}

fetch_wpt() {
    local dst="${SUITES_DIR}/wpt"
    if [ -d "${dst}/.git" ]; then
        echo "[fetch_suites] wpt already present at ${dst}; updating sparse-checkout..."
    else
        echo "[fetch_suites] Sparse-cloning web-platform-tests/wpt..."
        git clone --depth 1 --filter=blob:none --no-checkout --sparse https://github.com/web-platform-tests/wpt.git "${dst}"
    fi
    git -C "${dst}" sparse-checkout set --no-cone \
        /url/resources/urltestdata.json \
        /css/selectors/parsing \
        /css/mediaqueries \
        /css/css-flexbox \
        /css/css-grid \
        /css/CSS2/floats \
        /css/css-variables \
        /css/css-color \
        /dom/nodes \
        /dom/events \
        /shadow-dom \
        /custom-elements \
        /acid \
        /css/support/parsing-testcommon.js \
        /css/support/computed-testcommon.js \
        /css/support/shorthand-testcommon.js \
        /css/support/inheritance-testcommon.js \
        /css/support/interpolation-testcommon.js \
        /css/support/grid.css \
        /css/support/flexbox.css \
        /css/support/alignment.css \
        /css/support/width-keyword-classes.css \
        /css/support/height-keyword-classes.css \
        /fonts/ahem.css \
        /resources/check-layout-th.js
    git -C "${dst}" checkout -q
}

MODE="${1:-all}"
case "${MODE}" in
    html5lib) fetch_html5lib ;;
    test262)  fetch_test262 ;;
    wpt)      fetch_wpt ;;
    all)
        fetch_html5lib
        fetch_test262
        fetch_wpt
        ;;
    *)
        echo "Usage: $0 [all|html5lib|test262|wpt]" >&2
        exit 2
        ;;
esac
echo "[fetch_suites] Done."
