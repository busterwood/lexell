#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

LXLC="${LXLC:-./lexell/compiler/out/lxlc}"
OUT_DIR="lexweb/out"

if [[ ! -x "$LXLC" ]]; then
    echo "ERROR: Lexell compiler not found or not executable at $LXLC" >&2
    exit 1
fi

mkdir -p "$OUT_DIR"

echo "=== Building LexWeb binaries (-O) into $OUT_DIR ==="

echo "[1/6] lexui-host    (lexui/host/main.lxl)"
"$LXLC" -L lexui/host/plat_linux lexui/host/main.lxl -O -o "$OUT_DIR/lexui-host"

echo "[2/6] lexweb-shell  (lexweb/shell/lexweb.lxl)"
"$LXLC" -L lexui/host/plat_linux lexweb/shell/lexweb.lxl -O -o "$OUT_DIR/lexweb-shell"

echo "[3/6] lexweb-tab    (lexweb/tab/lexweb_tab.lxl)"
"$LXLC" -L lexui/host/plat_headless lexweb/tab/lexweb_tab.lxl -O -o "$OUT_DIR/lexweb-tab"

echo "[4/6] lexweb-net    (lexweb/net/net_daemon.lxl)"
"$LXLC" lexweb/net/net_daemon.lxl -O -o "$OUT_DIR/lexweb-net"

echo "[5/6] lexweb-media  (lexweb/media/media_daemon.lxl)"
"$LXLC" lexweb/media/media_daemon.lxl -O -o "$OUT_DIR/lexweb-media"

echo "[6/6] lexweb-replay (lexweb/corpus/replay_headless.lxl)"
"$LXLC" -L lexui/host/plat_headless lexweb/corpus/replay_headless.lxl -O -o "$OUT_DIR/lexweb-replay"

ls -lh "$OUT_DIR"/lexui-host "$OUT_DIR"/lexweb-{shell,tab,net,media,replay}
echo "=== Build complete ==="
