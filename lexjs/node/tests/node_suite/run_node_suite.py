#!/usr/bin/env python3
"""Official Node.js test/parallel/ conformance runner for lexnode."""

import argparse
import concurrent.futures
import os
import re
import subprocess
import sys
import time
from collections import defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
UPSTREAM = HERE / "upstream"
PARALLEL = UPSTREAM / "test" / "parallel"
DEFAULT_LEXNODE = HERE.parent.parent.parent / "out" / "lexnode"

# Core modules implemented by lexnode (matched by test-<prefix>-*.js or test-<prefix>.js)
MODULE_PREFIXES = [
    "path",
    "buffer",
    "events",
    "url",
    "querystring",
    "string-decoder",
    "assert",
    "util",
    "timers",
    "os",
    "fs",
    "stream",
    "crypto",
    "zlib",
    "net",
    "dgram",
    "http",
    "child-process",
    "process",
    "dns",
    "module",
    "readline",
]

# Skip patterns for internal / V8 / out-of-scope Node features
SKIP_FLAG_RE = re.compile(r"^//\s*Flags:.*(--expose-internals|--expose-gc|--allow-natives-syntax|--experimental-|--inspect|--prof|--jitless|--max-old-space-size|--trace-|internal/)", re.M)
SKIP_CODE_RE = re.compile(
    r"require\(['\"](?:internal/|node:(?:v8|vm|worker_threads|cluster|inspector|async_hooks|http2|perf_hooks|trace_events|diagnostics_channel|wasi|repl|sea|sqlite|quic|tls/internal))|"
    r"require\(['\"](?:v8|vm|worker_threads|cluster|inspector|async_hooks|http2|perf_hooks|trace_events|diagnostics_channel|wasi|repl|sea|sqlite|quic)['\"]\)|"
    r"from\s+['\"](?:internal/|node:(?:v8|vm|worker_threads|cluster|inspector|async_hooks|http2|perf_hooks|trace_events|diagnostics_channel|wasi|repl|sea|sqlite|quic))['\"]|"
    r"process\.binding\(|"
    r"internalBinding\(|"
    r"common\.hasFipsCrypto|test/addons|native_module|build/Release"
)
# Also skip tests specifically about V8 internals, inspector, worker threads, etc.
SKIP_NAME_RE = re.compile(
    r"-(?:internal|internals|inspector|worker|cluster|http2|v8|vm|async-hooks|perf-hooks|addons|cpp|napi|fips|openssl|wasi|sqlite|coverage|snapshot|sea|permission|policy|diagnostics-channel|watch-mode|test-runner|report|heapdump|prof|dtrace|etw|lttng|repl|proxy-env|quic)"
)


def classify_module(filename: str) -> str | None:
    stem = filename[:-3] if filename.endswith(".js") else filename
    for prefix in sorted(MODULE_PREFIXES, key=len, reverse=True):
        if stem == f"test-{prefix}" or stem.startswith(f"test-{prefix}-"):
            return prefix
    return None


def should_skip(path: Path) -> str | None:
    name = path.name
    if not name.endswith(".js"):
        return "not-js"
    if SKIP_NAME_RE.search(name):
        return "out-of-scope-name"
    try:
        src = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return "unreadable"
    if SKIP_FLAG_RE.search(src):
        return "flags-internal"
    if SKIP_CODE_RE.search(src):
        return "uses-internal-or-unsupported-mod"
    return None


def run_one(args):
    lexnode, path, timeout_s = args
    env = os.environ.copy()
    env.setdefault("NODE_TEST_KNOWN_GLOBALS", "0")
    env.setdefault("NODE_SKIP_FLAG_CHECK", "1")
    shim = HERE / "harness_shim.cjs"
    t0 = time.monotonic()
    try:
        res = subprocess.run(
            [str(lexnode), str(shim), str(path)],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=timeout_s,
            cwd=str(PARALLEL),
            env=env,
        )
        dt = time.monotonic() - t0
        if res.returncode == 0:
            return (path.name, "PASS", "", dt)
        err = (res.stderr or res.stdout).decode("utf-8", errors="replace").strip()
        first_err = ""
        for line in err.splitlines():
            line = line.strip()
            if line:
                first_err = line[:160]
                if any(k in line for k in ("Error", "Assert", "FAIL", "Cannot find", "Uncaught")):
                    break
        return (path.name, "FAIL", first_err or f"exit={res.returncode}", dt)
    except subprocess.TimeoutExpired:
        return (path.name, "TIMEOUT", f"timeout>{timeout_s}s", timeout_s)
    except Exception as e:
        return (path.name, "ERROR", str(e)[:160], time.monotonic() - t0)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--lexnode", default=str(DEFAULT_LEXNODE))
    ap.add_argument("--modules", default="", help="Comma-separated subset of module prefixes")
    ap.add_argument("--jobs", type=int, default=max(1, min(8, os.cpu_count() or 4)))
    ap.add_argument("--timeout", type=int, default=5)
    ap.add_argument("--limit", type=int, default=0, help="Max tests per module (0 = all)")
    ap.add_argument("--show-failures", type=int, default=30)
    args = ap.parse_args()

    if not PARALLEL.is_dir():
        print(f"ERROR: {PARALLEL} not found. Run ./fetch_node_suite.sh first.", file=sys.stderr)
        return 2

    only = {m.strip() for m in args.modules.split(",") if m.strip()} if args.modules else None
    discovered = defaultdict(list)
    skipped = defaultdict(int)
    skip_reasons = defaultdict(int)

    for entry in sorted(PARALLEL.iterdir()):
        if not entry.is_file():
            continue
        mod = classify_module(entry.name)
        if mod is None:
            continue
        if only and mod not in only:
            continue
        reason = should_skip(entry)
        if reason:
            skipped[mod] += 1
            skip_reasons[reason] += 1
            continue
        if args.limit and len(discovered[mod]) >= args.limit:
            continue
        discovered[mod].append(entry)

    work = []
    for mod in sorted(discovered):
        for p in discovered[mod]:
            work.append((args.lexnode, p, args.timeout))

    total_runnable = len(work)
    total_skipped = sum(skipped.values())
    print(f"=== Official Node.js test/parallel/ Conformance ({args.lexnode}) ===")
    print(f"Discovered: {total_runnable + total_skipped} | Skipped (internal/out-of-scope): {total_skipped} | Runnable: {total_runnable}")
    if skip_reasons:
        print("Skip breakdown:", ", ".join(f"{k}={v}" for k, v in sorted(skip_reasons.items())))

    results_by_mod = defaultdict(lambda: {"PASS": 0, "FAIL": 0, "TIMEOUT": 0, "ERROR": 0})
    err_patterns = defaultdict(int)
    sample_failures = []

    t0 = time.monotonic()
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as ex:
        for fname, status, msg, _dt in ex.map(run_one, work):
            mod = classify_module(fname) or "other"
            results_by_mod[mod][status] += 1
            if status != "PASS":
                # Normalize line/path/number noise for failure clustering
                norm = re.sub(r"/tmp/\S+|'[^']{20,}'|\"[^\"]{20,}\"|\d+", lambda m: "<X>" if m.group(0).isdigit() else m.group(0)[:18] + "...", msg)
                err_patterns[norm[:100]] += 1
                sample_failures.append((mod, fname, status, msg))
    elapsed = time.monotonic() - t0

    print(f"\n{'MODULE':<18} {'TOTAL':>6} {'SKIP':>6} {'RUN':>6} {'PASS':>6} {'FAIL':>6} {'TMO':>5} {'RATE':>7}")
    print(f"{'-'*18} {'-'*6} {'-'*6} {'-'*6} {'-'*6} {'-'*6} {'-'*5} {'-'*7}")
    grand_pass = grand_fail = grand_tmo = grand_err = 0
    for mod in sorted(set(list(results_by_mod.keys()) + list(skipped.keys()))):
        r = results_by_mod[mod]
        sk = skipped[mod]
        run = r["PASS"] + r["FAIL"] + r["TIMEOUT"] + r["ERROR"]
        tot = run + sk
        rate = f"{(100.0 * r['PASS'] / run):.1f}%" if run > 0 else "n/a"
        print(f"{mod:<18} {tot:>6} {sk:>6} {run:>6} {r['PASS']:>6} {r['FAIL']:>6} {r['TIMEOUT']:>5} {rate:>7}")
        grand_pass += r["PASS"]
        grand_fail += r["FAIL"]
        grand_tmo += r["TIMEOUT"]
        grand_err += r["ERROR"]

    grand_run = grand_pass + grand_fail + grand_tmo + grand_err
    grand_rate = f"{(100.0 * grand_pass / grand_run):.1f}%" if grand_run > 0 else "n/a"
    print(f"{'-'*18} {'-'*6} {'-'*6} {'-'*6} {'-'*6} {'-'*6} {'-'*5} {'-'*7}")
    print(f"{'TOTAL':<18} {grand_run + total_skipped:>6} {total_skipped:>6} {grand_run:>6} {grand_pass:>6} {grand_fail:>6} {grand_tmo:>5} {grand_rate:>7}  ({elapsed:.1f}s)")

    if err_patterns:
        print("\nTop failure patterns:")
        for pat, cnt in sorted(err_patterns.items(), key=lambda x: -x[1])[:20]:
            print(f"  {cnt:>4}x  {pat}")

    if args.show_failures > 0 and sample_failures:
        print(f"\nSample failures (first {args.show_failures}):")
        for mod, fname, status, msg in sample_failures[:args.show_failures]:
            print(f"  [{status}] {fname}: {msg}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
