#!/usr/bin/env bash
# Unified, memory-isolated open-source conformance runner for LexWeb.
# Runs html5lib-tests, TC39 Test262 (core subset), and sparse WPT inside
# per-invocation systemd cgroup MemoryMax caps (0 swap) so a runaway test
# can never OOM the host terminal or desktop session.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${ROOT}"

LXLC="${LXLC:-./lexell/compiler/out/lxlc}"
OUT_DIR="lexweb/out"
CONF_DIR="lexweb/conformance"
SUITES_DIR="${CONF_DIR}/suites"
MEM_MAX="${CONFORMANCE_MEM_MAX:-1024M}"
TIMEOUT_SEC="${CONFORMANCE_TIMEOUT_SEC:-300}"

RUN_HTML5=0
RUN_TEST262=0
RUN_WPT=0
SKIP_BUILD=0
EXTRA_ARGS=()

while [ $# -gt 0 ]; do
    case "$1" in
        --html5|--html5lib) RUN_HTML5=1; shift ;;
        --test262)          RUN_TEST262=1; shift ;;
        --wpt)              RUN_WPT=1; shift ;;
        --all)              RUN_HTML5=1; RUN_TEST262=1; RUN_WPT=1; shift ;;
        --no-build)         SKIP_BUILD=1; shift ;;
        --mem)
            if [ $# -lt 2 ]; then echo "Error: --mem requires a value (e.g. 1024M)" >&2; exit 2; fi
            MEM_MAX="$2"; shift 2 ;;
        --timeout)
            if [ $# -lt 2 ]; then echo "Error: --timeout requires a value in seconds" >&2; exit 2; fi
            TIMEOUT_SEC="$2"; shift 2 ;;
        -h|--help)
            cat <<EOF
Usage: $0 [--all | --html5 | --test262 | --wpt] [--mem 1024M] [--timeout 300] [--no-build] [-- <runner-args>]
Defaults to --all with MemoryMax=${MEM_MAX}, MemorySwapMax=0, timeout=${TIMEOUT_SEC}s.
EOF
            exit 0
            ;;
        --)
            shift
            EXTRA_ARGS+=("$@")
            break
            ;;
        *)
            EXTRA_ARGS+=("$1")
            shift
            ;;
    esac
done

if [ "${RUN_HTML5}" -eq 0 ] && [ "${RUN_TEST262}" -eq 0 ] && [ "${RUN_WPT}" -eq 0 ]; then
    RUN_HTML5=1
    RUN_TEST262=1
    RUN_WPT=1
fi

SUITE_COUNT=$(( RUN_HTML5 + RUN_TEST262 + RUN_WPT ))
if [ "${SUITE_COUNT}" -gt 1 ] && [ "${#EXTRA_ARGS[@]}" -gt 0 ]; then
    echo "Error: runner-specific extra args (${EXTRA_ARGS[*]}) require selecting a single suite (--html5, --test262, or --wpt)." >&2
    exit 2
fi

mkdir -p "${OUT_DIR}"

# Run a command inside an isolated transient cgroup with hard RAM cap and 0 swap.
run_isolated() {
    if command -v systemd-run >/dev/null 2>&1 && systemd-run --user --scope -p MemoryMax=64M -p MemorySwapMax=0 --quiet -- true 2>/dev/null; then
        systemd-run --user --scope \
            -p "MemoryMax=${MEM_MAX}" \
            -p "MemorySwapMax=0" \
            --quiet -- \
            timeout -k 5s "${TIMEOUT_SEC}s" "$@"
    else
        # Portable fallback: virtual memory cap (in KiB) + timeout with SIGKILL follow-up
        local kb=1048576
        case "${MEM_MAX}" in
            *G|*g) kb=$(( ${MEM_MAX%[Gg]} * 1024 * 1024 )) ;;
            *M|*m) kb=$(( ${MEM_MAX%[Mm]} * 1024 )) ;;
            *K|*k) kb=$(( ${MEM_MAX%[Kk]} )) ;;
            *[0-9]) kb=$(( MEM_MAX / 1024 )) ;;
        esac
        ( ulimit -v "${kb}" 2>/dev/null || true; exec timeout -k 5s "${TIMEOUT_SEC}s" "$@" )
    fi
}

ensure_suite() {
    local suite="$1"
    local marker="$2"
    if [ ! -e "${marker}" ]; then
        echo "[conformance] Missing ${suite}; fetching via ${CONF_DIR}/fetch_suites.sh..."
        "${CONF_DIR}/fetch_suites.sh" "${suite}"
    fi
}

build_runner() {
    local name="$1"
    shift
    if [ "${SKIP_BUILD}" -eq 1 ] && [ -x "${OUT_DIR}/${name}" ]; then
        return
    fi
    echo "[conformance] Building ${OUT_DIR}/${name}..."
    "${LXLC}" -O "$@" -o "${OUT_DIR}/${name}"
}

echo "========================================================================"
echo "  LexWeb Open-Source Conformance Scorecard (MemoryMax=${MEM_MAX}, Swap=0)"
echo "========================================================================"

if [ "${RUN_HTML5}" -eq 1 ]; then
    ensure_suite html5lib "${SUITES_DIR}/html5lib-tests/tree-construction"
    build_runner conformance-html5lib -L lexweb/dom "${CONF_DIR}/run_html5lib.lxl"
    echo ""
    echo ">>> [1/3] html5lib-tests (HTML5 Tree Construction)"
    echo "------------------------------------------------------------------------"
    run_isolated "./${OUT_DIR}/conformance-html5lib" "${EXTRA_ARGS[@]}"
fi

if [ "${RUN_TEST262}" -eq 1 ]; then
    ensure_suite test262 "${SUITES_DIR}/test262/harness"
    build_runner conformance-test262 -L lexweb/js "${CONF_DIR}/run_test262.lxl"
    echo ""
    echo ">>> [2/3] TC39 Test262 (Core ES Language + Built-ins)"
    echo "------------------------------------------------------------------------"
    run_isolated "./${OUT_DIR}/conformance-test262" "${EXTRA_ARGS[@]}"
fi

if [ "${RUN_WPT}" -eq 1 ]; then
    ensure_suite wpt "${SUITES_DIR}/wpt/url/resources/urltestdata.json"
    build_runner conformance-wpt -L lexweb/dom -L lexweb/css -L lexweb/js -L lexweb/net -L lexweb/shell "${CONF_DIR}/run_wpt.lxl"
    echo ""
    echo ">>> [3/3] Web Platform Tests (URL + DOM + CSS Selectors/MQ/Flex/Grid/Floats)"
    echo "------------------------------------------------------------------------"
    run_isolated "./${OUT_DIR}/conformance-wpt" "${EXTRA_ARGS[@]}"
fi

echo ""
echo "========================================================================"
echo "  Conformance run complete."
echo "========================================================================"
