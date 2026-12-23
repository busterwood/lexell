#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITES_DIR="${SCRIPT_DIR}/suites"
mkdir -p "${SUITES_DIR}"

fetch_octane() {
    local dst="${SUITES_DIR}/octane"
    if [ -d "${dst}/.git" ] && [ -f "${dst}/run.js" ]; then
        echo "[fetch_suites] Octane 2.0 already present at ${dst}"
    else
        echo "[fetch_suites] Cloning chromium/octane..."
        rm -rf "${dst}"
        git clone --depth 1 https://github.com/chromium/octane.git "${dst}"
    fi
}

fetch_sunspider() {
    local dst="${SUITES_DIR}/sunspider"
    if [ -d "${dst}/sunspider-1.0.2" ] && [ -f "${dst}/sunspider-1.0.2/3d-cube.js" ]; then
        echo "[fetch_suites] SunSpider 1.0.2 already present at ${dst}/sunspider-1.0.2"
    else
        echo "[fetch_suites] Sparse-cloning SunSpider 1.0.2 from WebKit/WebKit..."
        rm -rf "${dst}"
        local tmp="${SUITES_DIR}/.webkit-sparse"
        rm -rf "${tmp}"
        git clone --depth 1 --filter=blob:none --no-checkout --sparse https://github.com/WebKit/WebKit.git "${tmp}"
        git -C "${tmp}" sparse-checkout set --no-cone /PerformanceTests/SunSpider/tests/sunspider-1.0.2
        git -C "${tmp}" checkout -q
        mkdir -p "${dst}"
        mv "${tmp}/PerformanceTests/SunSpider/tests/sunspider-1.0.2" "${dst}/sunspider-1.0.2"
        rm -rf "${tmp}"
    fi
}

fetch_quickjs() {
    local dst="${SUITES_DIR}/quickjs"
    if [ -x "${dst}/qjs" ]; then
        echo "[fetch_suites] QuickJS already built at ${dst}/qjs"
        return
    fi
    if [ ! -d "${dst}/.git" ]; then
        echo "[fetch_suites] Cloning bellard/quickjs..."
        rm -rf "${dst}"
        git clone --depth 1 https://github.com/bellard/quickjs.git "${dst}"
    fi
    echo "[fetch_suites] Building QuickJS (qjs)..."
    make -C "${dst}" -j4 qjs
}

fetch_speedometer3() {
    local dst="${SUITES_DIR}/speedometer3"
    if [ -d "${dst}/.git" ] && [ -f "${dst}/resources/tests.mjs" ]; then
        echo "[fetch_suites] Speedometer 3.1 already present at ${dst}"
    else
        echo "[fetch_suites] Cloning WebKit/Speedometer (release/3.1)..."
        rm -rf "${dst}"
        git clone --depth 1 --branch release/3.1 https://github.com/WebKit/Speedometer.git "${dst}"
    fi
}

fetch_awfy() {
    local dst="${SUITES_DIR}/awfy"
    if [ -d "${dst}/benchmarks/JavaScript" ] && [ -f "${dst}/benchmarks/JavaScript/harness.js" ]; then
        echo "[fetch_suites] AreWeFastYet (JS) already present at ${dst}"
    else
        echo "[fetch_suites] Sparse-cloning AreWeFastYet JS benchmarks from smarr/are-we-fast-yet..."
        rm -rf "${dst}"
        git clone --depth 1 --filter=blob:none --no-checkout --sparse https://github.com/smarr/are-we-fast-yet.git "${dst}"
        git -C "${dst}" sparse-checkout set --no-cone /benchmarks/JavaScript
        git -C "${dst}" checkout -q
    fi
}

fetch_jetstream2() {
    local dst="${SUITES_DIR}/jetstream2"
    if [ -d "${dst}/.git" ] && [ -f "${dst}/cli.js" ]; then
        echo "[fetch_suites] JetStream 2.2 already present at ${dst}"
    else
        echo "[fetch_suites] Cloning WebKit/JetStream (JetStream2.2)..."
        rm -rf "${dst}"
        git clone --depth 1 --branch JetStream2.2 https://github.com/WebKit/JetStream.git "${dst}"
    fi
}

MODE="${1:-all}"
case "${MODE}" in
    octane)       fetch_octane ;;
    sunspider)    fetch_sunspider ;;
    quickjs)      fetch_quickjs ;;
    speedometer3) fetch_speedometer3 ;;
    awfy)         fetch_awfy ;;
    jetstream2)   fetch_jetstream2 ;;
    all)
        fetch_octane
        fetch_sunspider
        fetch_quickjs
        fetch_speedometer3
        fetch_awfy
        fetch_jetstream2
        ;;
    *)
        echo "Usage: $0 [all|octane|sunspider|quickjs|speedometer3|awfy|jetstream2]" >&2
        exit 2
        ;;
esac
echo "[fetch_suites] Done."
