#!/usr/bin/env bash
set -euo pipefail

ROOT="/home/chris/Work/lexell-lexjs-node"
cd "$ROOT"

LXLC="./lexell/compiler/out/lxlc"
LEXNODE="./lexjs/out/lexnode"
TEST_BIN="./lexjs/out/test_phase0"

echo "=== Building lexnode & test_phase0 ==="
"$LXLC" -O -o "$LEXNODE" lexjs/cli/lexnode.lxl
"$LXLC" -O -o "$TEST_BIN" lexjs/node/tests/test_phase0.lxl

echo "=== Running test_phase0 with LXL_CHECK=1 ==="
LXL_CHECK=1 "$TEST_BIN"

echo "=== Testing lexnode CLI flags with LXL_CHECK=1 ==="
VER="$(LXL_CHECK=1 "$LEXNODE" -v)"
test "$VER" = "v22.0.0-lexjs"
echo "  -v: $VER"

LXL_CHECK=1 "$LEXNODE" -h | grep -q "Usage: lexnode"
echo "  -h: ok"

OUT="$(LXL_CHECK=1 "$LEXNODE" -e "console.log(6 * 7)")"
test "$OUT" = "42"
echo "  -e (jit): $OUT"

OUT="$(LXL_CHECK=1 "$LEXNODE" --no-jit -e "console.log(6 * 7)")"
test "$OUT" = "42"
echo "  -e (--no-jit): $OUT"

OUT="$(LXL_CHECK=1 "$LEXNODE" -p "20 + 22")"
test "$OUT" = "42"
echo "  -p (jit): $OUT"

OUT="$(LXL_CHECK=1 "$LEXNODE" --no-jit -p "'hi' + '!'")"
test "$OUT" = "hi!"
echo "  -p (--no-jit): $OUT"

OUT="$(LXL_CHECK=1 "$LEXNODE" --input-type=module -e "import proc from 'node:process'; console.log(proc.version)")"
test "$OUT" = "v22.0.0-lexjs"
echo "  --input-type=module: $OUT"

TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

cat > "$TMPDIR/args_hb.js" <<'EOF'
#!/usr/bin/env node
console.log(process.argv.slice(2).join(","));
EOF

OUT="$(LXL_CHECK=1 "$LEXNODE" "$TMPDIR/args_hb.js" --foo bar --no-jit)"
test "$OUT" = "--foo,bar,--no-jit"
echo "  script args passthrough: $OUT"

cat > "$TMPDIR/mod_hb.mjs" <<'EOF'
#!/usr/bin/env node
import proc from 'node:process';
function CustomErr(m) {
  this.name = 'CustomErr';
  this.message = m;
  Error.captureStackTrace(this, CustomErr);
}
const e = new CustomErr('boom');
console.log(proc.platform, import.meta.url.endsWith('/mod_hb.mjs'), import.meta.filename.endsWith('/mod_hb.mjs'), import.meta.dirname === process.argv[1].slice(0, process.argv[1].lastIndexOf('/')), e.stack.includes('CustomErr: boom'));
EOF

OUT="$(LXL_CHECK=1 "$LEXNODE" "$TMPDIR/mod_hb.mjs")"
test "$OUT" = "linux true true true true"
echo "  .mjs hashbang + node:process + import.meta + captureStackTrace: $OUT"

LXL_CHECK=1 "$LEXNODE" -c "$TMPDIR/args_hb.js"
echo "  -c valid script: ok"

LXL_CHECK=1 "$LEXNODE" -c "$TMPDIR/mod_hb.mjs"
echo "  -c valid module: ok"

cat > "$TMPDIR/bad.js" <<'EOF'
function ( {
EOF
if LXL_CHECK=1 "$LEXNODE" -c "$TMPDIR/bad.js" 2>/dev/null; then
    echo "FAIL: -c should fail on syntax error"
    exit 1
fi
echo "  -c syntax error: ok"

set +e
LXL_CHECK=1 "$LEXNODE" -e "process.exit(7)"
RC=$?
set -e
test "$RC" -eq 7
echo "  process.exit(7): exit code $RC (zero leaks)"

echo "=== ALL PHASE 0 CHECKS PASSED ==="
