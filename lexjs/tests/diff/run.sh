#!/usr/bin/env bash
# Compare lexjs (interpreter and JIT) with node on each script here, or on the given ones.
# Usage: lexjs/tests/diff/run.sh path/to/lexjs-cli [script.js...]
set -u
cli=$1; shift
[ $# -gt 0 ] || set -- "$(dirname "$0")"/*.js
status=0
for f in "$@"; do
  want=$(node -e "globalThis.print=console.log;require('vm').runInThisContext(require('fs').readFileSync('$f','utf8'))")
  for mode in --no-jit ""; do
    got=$($cli $mode "$f" 2>&1)
    if [ "$got" != "$want" ]; then
      echo "FAIL $f ${mode:-jit}"
      diff <(printf '%s\n' "$want") <(printf '%s\n' "$got") | cut -c1-300 | head -8
      status=1
    else
      echo "ok   $f ${mode:-jit}"
    fi
  done
done
exit $status
