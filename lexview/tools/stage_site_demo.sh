#!/bin/sh
# Rebuild lexview.wasm + cap-partition.lexw.wasm and stage a self-contained static
# web bundle into the target directory (default: lexview/out/demo).
#
# Usage:
#   lexview/tools/stage_site_demo.sh [target_demo_dir]
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
LEXVIEW_DIR="$REPO_ROOT/lexview"
WEB_DIR="$LEXVIEW_DIR/web"
BUILD_WASM="$SCRIPT_DIR/build_wasm.sh"
TARGET_DIR="${1:-${LEXVIEW_STAGE_DIR:-$LEXVIEW_DIR/out/demo}}"

echo "==> Rebuilding lexview.wasm..."
"$BUILD_WASM" "$LEXVIEW_DIR/engine/main.lxl" -o "$WEB_DIR/lexview.wasm"

echo "==> Rebuilding cap-partition.lexw.wasm..."
"$BUILD_WASM" "$LEXVIEW_DIR/widgets/cap_partition.lxl" -o "$WEB_DIR/widgets/cap-partition.lexw.wasm"

echo "==> Rebuilding mermaid.lexw.wasm..."
"$BUILD_WASM" "$LEXVIEW_DIR/widgets/mermaid_widget.lxl" -o "$WEB_DIR/widgets/mermaid.lexw.wasm"

echo "==> Staging self-contained bundle to $TARGET_DIR..."
rm -rf "$TARGET_DIR"
mkdir -p "$TARGET_DIR/demos" "$TARGET_DIR/widgets" "$TARGET_DIR/media"

cp "$WEB_DIR/index.html" "$TARGET_DIR/index.html"
cp "$WEB_DIR/lexview.wasm" "$TARGET_DIR/lexview.wasm"
cp "$WEB_DIR/lexview-host.js" "$TARGET_DIR/lexview-host.js"
cp "$WEB_DIR/lexw-runner.js" "$TARGET_DIR/lexw-runner.js"
cp "$WEB_DIR/demo-backend.js" "$TARGET_DIR/demo-backend.js"
cp "$WEB_DIR/widgets/"*.wasm "$TARGET_DIR/widgets/"
cp "$WEB_DIR/demos/"* "$TARGET_DIR/demos/"
if [ -d "$WEB_DIR/media" ]; then
    cp "$WEB_DIR/media/"* "$TARGET_DIR/media/"
fi

echo ""
echo "==> Staged Preview Bundle Size Audit ($TARGET_DIR):"
printf "%-36s %10s %10s\n" "Asset" "Raw (B)" "Gzip (B)"
printf "%-36s %10s %10s\n" "------------------------------------" "----------" "----------"

TOTAL_RAW=0
TOTAL_GZ=0
for f in $(cd "$TARGET_DIR" && find . -type f | sed 's|^\./||' | sort); do
    RAW=$(wc -c < "$TARGET_DIR/$f" | tr -d ' ')
    GZ=$(gzip -c -9 "$TARGET_DIR/$f" | wc -c | tr -d ' ')
    TOTAL_RAW=$((TOTAL_RAW + RAW))
    TOTAL_GZ=$((TOTAL_GZ + GZ))
    printf "%-36s %10d %10d\n" "$f" "$RAW" "$GZ"
done
printf "%-36s %10s %10s\n" "------------------------------------" "----------" "----------"
printf "%-36s %10d %10d\n" "TOTAL" "$TOTAL_RAW" "$TOTAL_GZ"
