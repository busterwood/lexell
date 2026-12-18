#!/usr/bin/env python3
"""
Head-to-head open-source JavaScript benchmark runner for LexWeb (lexjs).

Runs SunSpider 1.0.2 (26 benchmarks, ms, lower is better) and
Octane 2.0 (15 suite groups / 17 scores, higher is better) across:
  - lexjs      (LexWeb single-pass bytecode compiler + register VM)
  - quickjs    (Fabrice Bellard's QuickJS C bytecode interpreter)
  - v8-jitless (Node.js / V8 Ignition bytecode interpreter, --jitless)
  - v8-jit     (Node.js / V8 full JIT ceiling)
"""

import argparse
import json
import math
import os
import re
import shutil
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BENCH_DIR = ROOT / "lexweb" / "benchmarks"
SUITES_DIR = BENCH_DIR / "suites"
OUT_DIR = ROOT / "lexweb" / "out"

OCTANE_GROUPS = [
    ("Richards", ["richards.js"]),
    ("DeltaBlue", ["deltablue.js"]),
    ("Crypto", ["crypto.js"]),
    ("RayTrace", ["raytrace.js"]),
    ("EarleyBoyer", ["earley-boyer.js"]),
    ("RegExp", ["regexp.js"]),
    ("Splay", ["splay.js"]),
    ("NavierStokes", ["navier-stokes.js"]),
    ("PdfJS", ["pdfjs.js"]),
    ("Mandreel", ["mandreel.js"]),
    ("Gameboy", ["gbemu-part1.js", "gbemu-part2.js"]),
    ("CodeLoad", ["code-load.js"]),
    ("Box2D", ["box2d.js"]),
    ("zlib", ["zlib.js", "zlib-data.js"]),
    ("Typescript", ["typescript.js", "typescript-input.js", "typescript-compiler.js"]),
]


def discover_engines(selected):
    engines = {}
    lexjs = OUT_DIR / "lexjs-cli"
    if lexjs.is_file():
        engines["lexjs"] = [str(lexjs)]
    qjs = SUITES_DIR / "quickjs" / "qjs"
    if qjs.is_file():
        engines["quickjs"] = [str(qjs), "--std"]
    node = shutil.which("node")
    if node:
        engines["v8-jitless"] = [node, "--jitless"]
        engines["v8-jit"] = [node]
    if selected:
        return {k: engines[k] for k in selected if k in engines}
    return engines


def engine_prelude(engine_name):
    if engine_name == "lexjs":
        return "var __benchNow = __nowMs;\n"
    if engine_name == "quickjs":
        return (
            "var load = std.loadScript;\n"
            "var read = std.loadFile;\n"
            "var __benchNow = function() { return os.now(); };\n"
        )
    # node / v8
    return (
        "const __fs = require('fs');\n"
        "const __vm = require('vm');\n"
        "globalThis.print = function(...a) { console.log(a.join(' ')); };\n"
        "globalThis.read = function(p) { return __fs.readFileSync(p, 'utf8'); };\n"
        "globalThis.load = function(p) { return __vm.runInThisContext(__fs.readFileSync(p, 'utf8'), { filename: p }); };\n"
        "globalThis.__benchNow = function() { return performance.now(); };\n"
    )


def run_js(cmd_prefix, code, cwd, timeout_s):
    try:
        cp = subprocess.run(
            cmd_prefix + ["-e", code],
            cwd=str(cwd),
            capture_output=True,
            text=True,
            timeout=timeout_s,
        )
        return cp.returncode, cp.stdout, cp.stderr, False
    except subprocess.TimeoutExpired as exc:
        out = exc.stdout.decode("utf-8", "replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")
        err = exc.stderr.decode("utf-8", "replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")
        return -1, out, err, True


def run_sunspider(engines, runs=5, timeout_s=30):
    ss_dir = SUITES_DIR / "sunspider" / "sunspider-1.0.2"
    tests = [line.strip() for line in (ss_dir / "LIST").read_text().splitlines() if line.strip()]
    results = {eng: {} for eng in engines}

    print(f"\n=== SunSpider 1.0.2 ({len(tests)} tests, median of up to {runs} runs, lower ms is better) ===", flush=True)
    for eng, cmd in engines.items():
        print(f"  [{eng}] running...", end="", flush=True)
        prelude = engine_prelude(eng)
        passed = 0
        for test in tests:
            js_file = f"{test}.js"
            code = (
                prelude
                + f"var __t0 = __benchNow();\n"
                + f"load({json.dumps(js_file)});\n"
                + "var __dt = __benchNow() - __t0;\n"
                + "print('__SS_MS__ ' + __dt.toFixed(4));\n"
            )
            samples = []
            err_msg = None
            target_runs = runs
            i = 0
            while i < target_runs:
                rc, out, err, timed_out = run_js(cmd, code, ss_dir, timeout_s)
                if timed_out:
                    err_msg = f"TIMEOUT({timeout_s}s)"
                    break
                if rc != 0:
                    first_err = (err.strip() or out.strip()).splitlines()
                    err_msg = (first_err[0] if first_err else f"exit={rc}")[:90]
                    break
                m = re.search(r"__SS_MS__\s+([0-9.eE+-]+)", out)
                if not m:
                    err_msg = "no timing output"
                    break
                ms = float(m.group(1))
                samples.append(ms)
                # Keep slow interpreter benchmarks reasonable without skewing median
                if i == 0 and ms > 1500.0:
                    target_runs = min(runs, 2)
                elif i == 0 and ms > 400.0:
                    target_runs = min(runs, 3)
                i += 1
            if err_msg:
                results[eng][test] = {"ok": False, "error": err_msg}
            else:
                med = statistics.median(samples)
                results[eng][test] = {"ok": True, "ms": med, "samples": samples}
                passed += 1
        total_ms = sum(v["ms"] for v in results[eng].values() if v["ok"])
        print(f" {passed}/{len(tests)} passed, total={total_ms:.1f} ms", flush=True)
    return tests, results


def run_octane(engines, timeout_s=75):
    oct_dir = SUITES_DIR / "octane"
    results = {eng: {} for eng in engines}
    all_score_names = []

    print(f"\n=== Octane 2.0 ({len(OCTANE_GROUPS)} suite groups, official score, higher is better) ===", flush=True)
    for eng, cmd in engines.items():
        print(f"  [{eng}] running...", flush=True)
        prelude = engine_prelude(eng)
        for group_name, files in OCTANE_GROUPS:
            loads = "\n".join(f"load({json.dumps(f)});" for f in ["base.js"] + files)
            code = (
                prelude
                + loads
                + "\n"
                + "BenchmarkSuite.config.doWarmup = undefined;\n"
                + "BenchmarkSuite.config.doDeterministic = undefined;\n"
                + "BenchmarkSuite.RunSuites({\n"
                + "  NotifyResult: function(name, res) { print('__OCT_RES__ ' + name + ': ' + res); },\n"
                + "  NotifyError: function(name, err) { print('__OCT_ERR__ ' + name + ': ' + err); },\n"
                + "  NotifyScore: function(score) { print('__OCT_SCORE__ ' + score); }\n"
                + "});\n"
            )
            rc, out, err, timed_out = run_js(cmd, code, oct_dir, timeout_s)
            if timed_out:
                results[eng][group_name] = {"ok": False, "error": f"TIMEOUT({timeout_s}s)"}
                if group_name not in all_score_names:
                    all_score_names.append(group_name)
                print(f"    {group_name:16s} TIMEOUT({timeout_s}s)", flush=True)
                continue
            found_any = False
            for line in out.splitlines():
                m_res = re.match(r"__OCT_RES__\s+([^:]+):\s*(.+)", line)
                if m_res:
                    nm = m_res.group(1).strip()
                    val_s = m_res.group(2).strip()
                    if nm not in all_score_names:
                        all_score_names.append(nm)
                    try:
                        val = float(val_s)
                        if math.isnan(val) or val <= 0:
                            results[eng][nm] = {"ok": False, "error": f"invalid({val_s})"}
                        else:
                            results[eng][nm] = {"ok": True, "score": val}
                            print(f"    {nm:16s} {val:8.0f}", flush=True)
                    except ValueError:
                        results[eng][nm] = {"ok": False, "error": val_s[:80]}
                        print(f"    {nm:16s} ERR: {val_s[:80]}", flush=True)
                    found_any = True
                    continue
                m_err = re.match(r"__OCT_ERR__\s+([^:]+):\s*(.+)", line)
                if m_err:
                    nm = m_err.group(1).strip()
                    msg = m_err.group(2).strip()[:90]
                    if nm not in all_score_names:
                        all_score_names.append(nm)
                    results[eng][nm] = {"ok": False, "error": msg}
                    print(f"    {nm:16s} ERR: {msg}", flush=True)
                    found_any = True
            if not found_any:
                first_err = (err.strip() or out.strip()).splitlines()
                msg = (first_err[0] if first_err else f"exit={rc}")[:90]
                results[eng][group_name] = {"ok": False, "error": msg}
                if group_name not in all_score_names:
                    all_score_names.append(group_name)
                print(f"    {group_name:16s} FAIL: {msg}", flush=True)
    return all_score_names, results


def geomean(vals):
    if not vals:
        return 0.0
    return math.exp(sum(math.log(v) for v in vals) / len(vals))


def print_sunspider_table(tests, results, engines):
    eng_list = list(engines.keys())
    print("\n## SunSpider 1.0.2 Results (ms, lower is better)\n")
    hdr = "| Benchmark | " + " | ".join(eng_list) + " | lexjs / quickjs | lexjs / v8-jitless |"
    sep = "| :--- | " + " | ".join(["---:"] * len(eng_list)) + " | ---: | ---: |"
    print(hdr)
    print(sep)
    for t in tests:
        row = [t]
        for e in eng_list:
            r = results[e].get(t, {})
            row.append(f"{r['ms']:.2f}" if r.get("ok") else r.get("error", "ERR")[:24])
        lx = results.get("lexjs", {}).get(t, {})
        qj = results.get("quickjs", {}).get(t, {})
        vj = results.get("v8-jitless", {}).get(t, {})
        row.append(f"{lx['ms'] / qj['ms']:.2f}x" if lx.get("ok") and qj.get("ok") and qj["ms"] > 0 else "-")
        row.append(f"{lx['ms'] / vj['ms']:.2f}x" if lx.get("ok") and vj.get("ok") and vj["ms"] > 0 else "-")
        print("| " + " | ".join(row) + " |")

    shared = [t for t in tests if all(results[e].get(t, {}).get("ok") for e in eng_list)]
    totals = {e: sum(results[e][t]["ms"] for t in shared) for e in eng_list}
    row = [f"**TOTAL ({len(shared)}/{len(tests)} shared)**"]
    for e in eng_list:
        row.append(f"**{totals[e]:.1f}**")
    row.append(f"**{totals['lexjs'] / totals['quickjs']:.2f}x**" if "lexjs" in totals and "quickjs" in totals and totals["quickjs"] > 0 else "-")
    row.append(f"**{totals['lexjs'] / totals['v8-jitless']:.2f}x**" if "lexjs" in totals and "v8-jitless" in totals and totals["v8-jitless"] > 0 else "-")
    print("| " + " | ".join(row) + " |")


def print_octane_table(names, results, engines):
    eng_list = list(engines.keys())
    print("\n## Octane 2.0 Results (official score, higher is better)\n")
    hdr = "| Benchmark | " + " | ".join(eng_list) + " | quickjs / lexjs | v8-jitless / lexjs |"
    sep = "| :--- | " + " | ".join(["---:"] * len(eng_list)) + " | ---: | ---: |"
    print(hdr)
    print(sep)
    for nm in names:
        row = [nm]
        for e in eng_list:
            r = results[e].get(nm, {})
            row.append(f"{r['score']:.0f}" if r.get("ok") else r.get("error", "ERR")[:28])
        lx = results.get("lexjs", {}).get(nm, {})
        qj = results.get("quickjs", {}).get(nm, {})
        vj = results.get("v8-jitless", {}).get(nm, {})
        row.append(f"{qj['score'] / lx['score']:.2f}x" if lx.get("ok") and qj.get("ok") and lx["score"] > 0 else "-")
        row.append(f"{vj['score'] / lx['score']:.2f}x" if lx.get("ok") and vj.get("ok") and lx["score"] > 0 else "-")
        print("| " + " | ".join(row) + " |")

    shared = [nm for nm in names if all(results[e].get(nm, {}).get("ok") for e in eng_list)]
    gms = {e: geomean([results[e][nm]["score"] for nm in shared]) for e in eng_list}
    row = [f"**GEOMEAN ({len(shared)}/{len(names)} shared)**"]
    for e in eng_list:
        row.append(f"**{gms[e]:.0f}**")
    row.append(f"**{gms['quickjs'] / gms['lexjs']:.2f}x**" if "lexjs" in gms and "quickjs" in gms and gms["lexjs"] > 0 else "-")
    row.append(f"**{gms['v8-jitless'] / gms['lexjs']:.2f}x**" if "lexjs" in gms and "v8-jitless" in gms and gms["lexjs"] > 0 else "-")
    print("| " + " | ".join(row) + " |")


def main():
    ap = argparse.ArgumentParser(description="Run SunSpider 1.0.2 & Octane 2.0 across JS engines")
    ap.add_argument("--suite", choices=["all", "sunspider", "octane"], default="all")
    ap.add_argument("--engines", nargs="+", choices=["lexjs", "quickjs", "v8-jitless", "v8-jit"])
    ap.add_argument("--runs", type=int, default=5, help="SunSpider runs per test (median)")
    ap.add_argument("--ss-timeout", type=int, default=30)
    ap.add_argument("--oct-timeout", type=int, default=75)
    ap.add_argument("--out", default=str(OUT_DIR / "js_bench_results.json"))
    args = ap.parse_args()

    engines = discover_engines(args.engines)
    if not engines:
        print("Error: no JS engines found.", file=sys.stderr)
        sys.exit(1)
    print(f"Engines: {', '.join(engines.keys())}", flush=True)

    report = {"timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "engines": list(engines.keys())}
    if args.suite in ("all", "sunspider"):
        ss_tests, ss_res = run_sunspider(engines, runs=args.runs, timeout_s=args.ss_timeout)
        report["sunspider"] = {"tests": ss_tests, "results": ss_res}
        print_sunspider_table(ss_tests, ss_res, engines)

    if args.suite in ("all", "octane"):
        oct_names, oct_res = run_octane(engines, timeout_s=args.oct_timeout)
        report["octane"] = {"names": oct_names, "results": oct_res}
        print_octane_table(oct_names, oct_res, engines)

    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    Path(args.out).write_text(json.dumps(report, indent=2))
    print(f"\nSaved JSON report to {args.out}", flush=True)


if __name__ == "__main__":
    main()
