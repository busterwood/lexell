#!/usr/bin/env bash
# Compare lexjs with node on generated programs; keeps the failing ones.
# Usage: lexjs/tests/fuzz/run.sh path/to/lexjs-cli [first-seed] [last-seed]
set -u
here=$(dirname "$0"); cli=$1; bad=0
out=$(mktemp -d)
for seed in $(seq "${2:-1}" "${3:-200}"); do
  python3 "$here/gen.py" "$seed" > "$out/s$seed.js"
  want=$(node -e "globalThis.print=console.log;require('vm').runInThisContext(require('fs').readFileSync('$out/s$seed.js','utf8'))")
  if [ "$(timeout 20 "$cli" "$out/s$seed.js" 2>&1)" != "$want" ]; then
    interp=ok; [ "$(timeout 40 "$cli" --no-jit "$out/s$seed.js" 2>&1)" = "$want" ] || interp=also-wrong
    echo "seed $seed differs (interpreter $interp): $out/s$seed.js"; bad=$((bad+1))
  else rm "$out/s$seed.js"; fi
done
rmdir "$out" 2>/dev/null
echo "bad=$bad"
[ $bad -eq 0 ]
