#!/usr/bin/env bash
set -euo pipefail

ROOT="/home/chris/Work/lexell-lexjs-node"
cd "$ROOT"

LEXNODE="$ROOT/lexjs/out/lexnode"
NODE_VER="$(node -v)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "================================================================================"
echo "  lexnode Consolidated Benchmark Suite  vs  node $NODE_VER"
echo "================================================================================"

echo ""
echo "--- 1. Cold Startup (-e '1+1', median of 15) ---"
python3 - "$LEXNODE" <<'PY'
import statistics, subprocess, sys, time
lex = sys.argv[1]
results = {}
for name, cmd in [("node", ["node", "-e", "1+1"]), ("lexnode", [lex, "-e", "1+1"])]:
    ts = []
    for _ in range(15):
        t0 = time.perf_counter()
        subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
        ts.append((time.perf_counter() - t0) * 1000)
    results[name] = statistics.median(ts)
    print(f"  {name:<10} median={statistics.median(ts):6.2f} ms  min={min(ts):6.2f} ms  max={max(ts):6.2f} ms")
ratio = results["lexnode"] / max(0.01, results["node"])
print(f"  speedup    {1/ratio:.2f}x faster cold start (ratio {ratio:.2f}x)")
PY

echo ""
echo "--- 2. Phase 1 Microbenchmarks (EventEmitter, Buffer, TextEncoder/Decoder, URL) ---"
echo "[node]"
node lexjs/node/tests/bench_phase1.mjs
echo "[lexnode]"
"$LEXNODE" lexjs/node/tests/bench_phase1.mjs

echo ""
echo "--- 3. Phase 3 Microbenchmarks (fs 1MB, fs 500 reads, path 50k, stream 4MB) ---"
echo "[node]"
node lexjs/node/tests/bench_phase3.mjs
echo "[lexnode]"
"$LEXNODE" lexjs/node/tests/bench_phase3.mjs

echo ""
echo "--- 4. Phase 4A Microbenchmarks (crypto SHA-256 / HMAC / AES-256-GCM, zlib) ---"
echo "[node]"
node lexjs/node/tests/bench_phase4a.mjs
echo "[lexnode]"
"$LEXNODE" lexjs/node/tests/bench_phase4a.mjs

echo ""
echo "--- 5. Phase 4B Microbenchmarks (TCP echo 1000x4KB, HTTP/1.1 seq & conc 500 reqs) ---"
echo "[node]"
node lexjs/node/tests/bench_phase4b.mjs
echo "[lexnode]"
"$LEXNODE" lexjs/node/tests/bench_phase4b.mjs

echo ""
echo "--- 6. Real-World Unmodified npm Apps (tsc, express, marked, acorn) ---"
./lexjs/node/tests/real_apps/run_real_apps.sh
