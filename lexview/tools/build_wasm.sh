#!/bin/sh
# Build any Lexell (.lxl) entry point to a freestanding WebAssembly (.wasm) module
# via `lxlc --wasm --emit-c` + `clang --target=wasm32 -nostdlib -Oz`.
#
# Usage:
#   lexview/tools/build_wasm.sh <input.lxl> [-o <out.wasm>] [-L <libroot>] [--emit-c <out.c>] [-O|-Oz] [--profile]
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
LXLC="${LXLC:-$REPO_ROOT/lexell/compiler/out/lxlc}"
export LXL_LIB="${LXL_LIB:-$REPO_ROOT/lexell/lib}"

if [ $# -lt 1 ]; then
    echo "usage: $0 <input.lxl> [-o <out.wasm>] [-L <libroot>] [--emit-c <out.c>] [-O|-Oz] [--profile]" >&2
    exit 1
fi

INPUT=""
OUT_WASM=""
KEEP_C=""
OPT_FLAG="-Oz"
LIB_FLAGS=""
PROFILE_MODE=0

while [ $# -gt 0 ]; do
    case "$1" in
        -o)
            shift
            OUT_WASM="$1"
            ;;
        --emit-c)
            shift
            KEEP_C="$1"
            ;;
        -L)
            shift
            LIB_FLAGS="$LIB_FLAGS -L $1"
            ;;
        -L*)
            LIB_FLAGS="$LIB_FLAGS $1"
            ;;
        -O|-O2|-Os|-Oz)
            OPT_FLAG="$1"
            ;;
        --profile)
            PROFILE_MODE=1
            ;;
        -h|--help)
            echo "usage: $0 <input.lxl> [-o <out.wasm>] [-L <libroot>] [--emit-c <out.c>] [-O|-Oz] [--profile]"
            exit 0
            ;;
        *)
            if [ -z "$INPUT" ]; then
                INPUT="$1"
            else
                echo "build_wasm.sh: unexpected argument: $1" >&2
                exit 1
            fi
            ;;
    esac
    shift
done

if [ -z "$INPUT" ]; then
    echo "build_wasm.sh: missing input .lxl file" >&2
    exit 1
fi

if [ ! -x "$LXLC" ]; then
    echo "build_wasm.sh: lxlc not found at $LXLC (run lexell/compiler/build.sh first)" >&2
    exit 1
fi

if [ -z "$OUT_WASM" ]; then
    case "$INPUT" in
        *.lxl) OUT_WASM="${INPUT%.lxl}.wasm" ;;
        *)     OUT_WASM="${INPUT}.wasm" ;;
    esac
fi

TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/lxl_wasm.XXXXXX")
trap 'rm -rf "$TMP_DIR"' EXIT

C_FILE="${KEEP_C:-$TMP_DIR/module.c}"
mkdir -p "$(dirname "$OUT_WASM")"
if [ -n "$KEEP_C" ]; then
    mkdir -p "$(dirname "$KEEP_C")"
fi

# shellcheck disable=SC2086
"$LXLC" "$INPUT" --wasm --emit-c $LIB_FLAGS -o "$C_FILE"

if [ "$PROFILE_MODE" -eq 1 ]; then
    clang --target=wasm32 -nostdlib "$OPT_FLAG" -g -w -std=gnu11 \
        -ffunction-sections -fdata-sections \
        -Wl,--no-entry -Wl,--gc-sections \
        -o "$OUT_WASM" "$C_FILE"
else
    clang --target=wasm32 -nostdlib "$OPT_FLAG" -w -std=gnu11 \
        -ffunction-sections -fdata-sections \
        -Wl,--no-entry -Wl,--gc-sections -Wl,--strip-all \
        -o "$OUT_WASM" "$C_FILE"
fi

RAW_BYTES=$(wc -c < "$OUT_WASM" | tr -d ' ')
GZ_BYTES=$(gzip -c -9 "$OUT_WASM" | wc -c | tr -d ' ')
echo "built $OUT_WASM (${RAW_BYTES} B raw, ${GZ_BYTES} B gzip)"
