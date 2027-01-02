#!/usr/bin/env bash
set -euo pipefail

# Shallow sparse checkout of official Node.js test/common/ and test/parallel/
# pinned to v22.14.0 (matches our target Node.js 22 API surface).

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
UPSTREAM="$SCRIPT_DIR/upstream"
REF="${NODE_TEST_REF:-v22.14.0}"

if [ -d "$UPSTREAM/.git" ]; then
    echo "Node.js test suite already present at $UPSTREAM — ensuring sparse-checkout includes test/fixtures"
    git -C "$UPSTREAM" sparse-checkout set test/common test/parallel test/fixtures
    git -C "$UPSTREAM" describe --tags --always 2>/dev/null || true
    exit 0
fi

rm -rf "$UPSTREAM"
echo "=== Fetching nodejs/node ($REF) test/common + test/parallel + test/fixtures (sparse, depth=1) ==="
git clone --depth=1 --branch "$REF" --filter=blob:none --sparse \
    https://github.com/nodejs/node.git "$UPSTREAM"
git -C "$UPSTREAM" sparse-checkout set test/common test/parallel test/fixtures
echo "=== Done! Fetched into $UPSTREAM ==="
ls "$UPSTREAM/test/parallel" | wc -l | xargs echo "Total test/parallel entries:"
