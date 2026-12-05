#!/bin/bash
# The gate for the BusyBox port: build, then every harness over every
# ported applet. Run from lexell/ in a worktree.
#
#     busybox/tests/gate.sh [OUTDIR]
#
# Builds OUTDIR/busybox (default a scratch dir), checks that applets.lxl is
# up to date with the modules, then runs BusyBox's testsuite, the
# side-by-side cases and the tmux screens. Exit 0 only if all pass.
set -u
# One gate at a time on this machine (agents share it): wait for the others.
exec 9>"$HOME/tpch/.bbgate.lock"
flock 9
LXLC=${LXLC:-$HOME/Work/lexell/lexell/compiler/out/lxlc}
out=${1:-$(mktemp -d "${TMPDIR:-/tmp}/bbgate.XXXXXX")}
mkdir -p "$out"
cd "$(dirname "$0")/../.." || exit 2
fail=0
cp busybox/applets.lxl "$out/applets.before"
python3 busybox/tools/gen.py applets >/dev/null
if ! cmp -s busybox/applets.lxl "$out/applets.before"; then
    echo "gate: applets.lxl was stale (regenerated; commit it)"; fail=1
fi
echo "== build"
flock -s ~/tpch/.bench.lock "$LXLC" busybox/busybox.lxl -o "$out/busybox" || { echo "gate: build failed"; exit 1; }
apps=$("$out/busybox" --list | tr '\n' ' ')
echo "== testsuite ($(echo $apps | wc -w) applets)"
flock -s ~/tpch/.bench.lock busybox/tests/testsuite.sh "$out/busybox" $apps > "$out/testsuite.log" 2>&1
grep -E '^(FAIL|PASS|SKIPPED|UNTESTED)' "$out/testsuite.log" | cut -d: -f1 | sort | uniq -c
# a test that fails for the port counts only if it passes for the reference
if grep -q '^FAIL' "$out/testsuite.log"; then
    REFBIN=${BB_REF:-$HOME/Work/ref/busybox-dl/busybox}/busybox
    flock -s ~/tpch/.bench.lock busybox/tests/testsuite.sh "$REFBIN" $apps > "$out/testsuite-ref.log" 2>&1
    grep '^FAIL' "$out/testsuite.log" | sort > "$out/fail-port"
    grep '^FAIL' "$out/testsuite-ref.log" | sort > "$out/fail-ref"
    comm -12 "$out/fail-port" "$out/fail-ref" | sed 's/^/  (fails for the reference too) /'
    if [ -n "$(comm -23 "$out/fail-port" "$out/fail-ref")" ]; then
        comm -23 "$out/fail-port" "$out/fail-ref"; fail=1
    fi
fi
echo "== difftest"
flock -s ~/tpch/.bench.lock python3 busybox/tests/difftest.py --bin "$out/busybox" -j 2 > "$out/difftest.log" 2>&1 || fail=1
tail -1 "$out/difftest.log"; grep '^FAIL' "$out/difftest.log"
echo "== tmux"
flock -s ~/tpch/.bench.lock python3 busybox/tests/tmuxtest.py --bin "$out/busybox" > "$out/tmux.log" 2>&1 || fail=1
tail -1 "$out/tmux.log"; grep '^FAIL' "$out/tmux.log"
echo "logs in $out"
[ $fail -eq 0 ] && echo "gate: PASS" || echo "gate: FAIL"
exit $fail
