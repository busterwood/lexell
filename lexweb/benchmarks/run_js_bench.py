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

# AreWeFastYet (AWFY) — 14 modern ES6 class/OOP/numeric benchmarks (innerIterations validated by verifyResult)
AWFY_BENCHMARKS = [
    ("Bounce", "bounce", 50),
    ("CD", "cd", 250),
    ("DeltaBlue", "deltablue", 12000),
    ("Havlak", "havlak", 15),
    ("Json", "json", 20),
    ("List", "list", 100),
    ("Mandelbrot", "mandelbrot", 500),
    ("NBody", "nbody", 100000),
    ("Permute", "permute", 50),
    ("Queens", "queens", 50),
    ("Richards", "richards", 20),
    ("Sieve", "sieve", 100),
    ("Storage", "storage", 50),
    ("Towers", "towers", 50),
]

# JetStream 2.2 modern JS subtests (ARES-6, CDJS, RexBench, Simple, SeaMonster/Kraken, Web Tooling, WSL)
# Excludes Octane/SunSpider duplicates, Wasm, and Web Workers.
JETSTREAM2_PLANS = [
    {
        "name": "Air",
        "files": [
            "./ARES-6/Air/symbols.js", "./ARES-6/Air/tmp_base.js", "./ARES-6/Air/arg.js",
            "./ARES-6/Air/basic_block.js", "./ARES-6/Air/code.js", "./ARES-6/Air/frequented_block.js",
            "./ARES-6/Air/inst.js", "./ARES-6/Air/opcode.js", "./ARES-6/Air/reg.js",
            "./ARES-6/Air/stack_slot.js", "./ARES-6/Air/tmp.js", "./ARES-6/Air/util.js",
            "./ARES-6/Air/custom.js", "./ARES-6/Air/liveness.js", "./ARES-6/Air/insertion_set.js",
            "./ARES-6/Air/allocate_stack.js", "./ARES-6/Air/payload-gbemu-executeIteration.js",
            "./ARES-6/Air/payload-imaging-gaussian-blur-gaussianBlur.js",
            "./ARES-6/Air/payload-airjs-ACLj8C.js", "./ARES-6/Air/payload-typescript-scanIdentifier.js",
            "./ARES-6/Air/benchmark.js",
        ],
        "iterations": 120, "worst": 4,
    },
    {
        "name": "Basic",
        "files": [
            "./ARES-6/Basic/ast.js", "./ARES-6/Basic/basic.js", "./ARES-6/Basic/caseless_map.js",
            "./ARES-6/Basic/lexer.js", "./ARES-6/Basic/number.js", "./ARES-6/Basic/parser.js",
            "./ARES-6/Basic/random.js", "./ARES-6/Basic/state.js", "./ARES-6/Basic/util.js",
            "./ARES-6/Basic/benchmark.js",
        ],
        "iterations": 120, "worst": 4,
    },
    {
        "name": "ML",
        "files": ["./ARES-6/ml/index.js", "./ARES-6/ml/benchmark.js"],
        "iterations": 60, "worst": 4,
    },
    {
        "name": "Babylon",
        "files": ["./ARES-6/Babylon/index.js", "./ARES-6/Babylon/benchmark.js"],
        "iterations": 120, "worst": 4,
    },
    {
        "name": "cdjs",
        "files": [
            "./cdjs/constants.js", "./cdjs/util.js", "./cdjs/red_black_tree.js",
            "./cdjs/call_sign.js", "./cdjs/vector_2d.js", "./cdjs/vector_3d.js",
            "./cdjs/motion.js", "./cdjs/reduce_collision_set.js", "./cdjs/simulator.js",
            "./cdjs/collision.js", "./cdjs/collision_detector.js", "./cdjs/benchmark.js",
        ],
        "iterations": 60, "worst": 3,
    },
    {
        "name": "FlightPlanner",
        "files": [
            "./RexBench/FlightPlanner/airways.js", "./RexBench/FlightPlanner/waypoints.js",
            "./RexBench/FlightPlanner/flight_planner.js", "./RexBench/FlightPlanner/expectations.js",
            "./RexBench/FlightPlanner/benchmark.js",
        ],
        "iterations": 120, "worst": 4,
    },
    {
        "name": "OfflineAssembler",
        "files": [
            "./RexBench/OfflineAssembler/registers.js", "./RexBench/OfflineAssembler/instructions.js",
            "./RexBench/OfflineAssembler/ast.js", "./RexBench/OfflineAssembler/parser.js",
            "./RexBench/OfflineAssembler/file.js", "./RexBench/OfflineAssembler/LowLevelInterpreter.js",
            "./RexBench/OfflineAssembler/LowLevelInterpreter32_64.js",
            "./RexBench/OfflineAssembler/LowLevelInterpreter64.js",
            "./RexBench/OfflineAssembler/InitBytecodes.js", "./RexBench/OfflineAssembler/expected.js",
            "./RexBench/OfflineAssembler/benchmark.js",
        ],
        "iterations": 80, "worst": 4,
    },
    {
        "name": "UniPoker",
        "files": [
            "./RexBench/UniPoker/poker.js", "./RexBench/UniPoker/expected.js",
            "./RexBench/UniPoker/benchmark.js",
        ],
        "iterations": 120, "worst": 4, "det_rng": True,
    },
    {"name": "async-fs", "files": ["./simple/file-system.js"], "iterations": 40, "worst": 3, "is_async": True},
    {"name": "float-mm.c", "files": ["./simple/float-mm.c.js"], "iterations": 15, "worst": 2},
    {"name": "hash-map", "files": ["./simple/hash-map.js"], "iterations": 120, "worst": 4},
    {"name": "ai-astar", "files": ["./SeaMonster/ai-astar.js"], "iterations": 120, "worst": 4},
    {"name": "gaussian-blur", "files": ["./SeaMonster/gaussian-blur.js"], "iterations": 120, "worst": 4},
    {"name": "stanford-crypto-aes", "files": ["./SeaMonster/sjlc.js", "./SeaMonster/stanford-crypto-aes.js"], "iterations": 120, "worst": 4},
    {"name": "stanford-crypto-pbkdf2", "files": ["./SeaMonster/sjlc.js", "./SeaMonster/stanford-crypto-pbkdf2.js"], "iterations": 120, "worst": 4},
    {"name": "stanford-crypto-sha256", "files": ["./SeaMonster/sjlc.js", "./SeaMonster/stanford-crypto-sha256.js"], "iterations": 120, "worst": 4},
    {"name": "json-stringify-inspector", "files": ["./SeaMonster/inspector-json-payload.js", "./SeaMonster/json-stringify-inspector.js"], "iterations": 20, "worst": 2},
    {"name": "json-parse-inspector", "files": ["./SeaMonster/inspector-json-payload.js", "./SeaMonster/json-parse-inspector.js"], "iterations": 20, "worst": 2},
    {"name": "acorn-wtb", "files": ["./web-tooling-benchmark/cli.js", "./web-tooling-benchmark/acorn.js"], "iterations": 5, "worst": 1},
    {"name": "babylon-wtb", "files": ["./web-tooling-benchmark/cli.js", "./web-tooling-benchmark/babylon.js"], "iterations": 5, "worst": 1},
    {"name": "chai-wtb", "files": ["./web-tooling-benchmark/cli.js", "./web-tooling-benchmark/chai.js"], "iterations": 5, "worst": 1},
    {"name": "coffeescript-wtb", "files": ["./web-tooling-benchmark/cli.js", "./web-tooling-benchmark/coffeescript.js"], "iterations": 5, "worst": 1},
    {"name": "espree-wtb", "files": ["./web-tooling-benchmark/cli.js", "./web-tooling-benchmark/espree.js"], "iterations": 5, "worst": 1},
    {"name": "jshint-wtb", "files": ["./web-tooling-benchmark/cli.js", "./web-tooling-benchmark/jshint.js"], "iterations": 5, "worst": 1},
    {"name": "lebab-wtb", "files": ["./web-tooling-benchmark/cli.js", "./web-tooling-benchmark/lebab.js"], "iterations": 5, "worst": 1},
    {"name": "prepack-wtb", "files": ["./web-tooling-benchmark/cli.js", "./web-tooling-benchmark/prepack.js"], "iterations": 5, "worst": 1},
    {"name": "uglify-js-wtb", "files": ["./web-tooling-benchmark/cli.js", "./web-tooling-benchmark/uglify-js.js"], "iterations": 5, "worst": 1},
]


def discover_engines(selected):
    engines = {}
    lexjs = OUT_DIR / "lexjs-cli"
    if lexjs.is_file():
        engines["lexjs"] = [str(lexjs)]
        engines["lexjs-t1"] = [str(lexjs), "--no-t2"]
    qjs = SUITES_DIR / "quickjs" / "qjs"
    if qjs.is_file():
        engines["quickjs"] = [str(qjs), "--std"]
    node = shutil.which("node")
    if node:
        engines["v8-jitless"] = [node, "--jitless"]
        engines["v8-jit"] = [node]
    sm = shutil.which("js140") or shutil.which("js128") or shutil.which("js")
    if sm:
        engines["sm-jitless"] = [sm, "--no-ion", "--no-baseline", "--no-blinterp"]
        engines["spidermonkey"] = [sm]
    if selected:
        return {k: engines[k] for k in selected if k in engines}
    # Default selection excludes lexjs-t1 / sm-jitless unless explicitly requested
    return {k: v for k, v in engines.items() if k not in ("lexjs-t1", "sm-jitless")}


def engine_prelude(engine_name):
    if engine_name in ("lexjs", "lexjs-t1"):
        return "var __benchNow = __nowMs;\n"
    if engine_name in ("spidermonkey", "sm-jitless"):
        return "var __benchNow = function() { return performance.now(); };\n"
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


def run_awfy(engines, warmup=3, iters=7, timeout_s=60):
    awfy_dir = SUITES_DIR / "awfy" / "benchmarks" / "JavaScript"
    results = {eng: {} for eng in engines}
    names = [b[0] for b in AWFY_BENCHMARKS]

    cjs_shim = """
var __cjsCache = {};
function __cjsRequire(p) {
  var key = p;
  if (key.slice(0, 2) === './') key = key.slice(2);
  if (key.slice(-3) !== '.js') key += '.js';
  if (__cjsCache[key]) return __cjsCache[key].exports;
  var mod = { exports: {} };
  __cjsCache[key] = mod;
  var src = read(key);
  var fn = new Function('exports', 'require', 'module', src);
  fn(mod.exports, __cjsRequire, mod);
  return mod.exports;
}
"""
    print(f"\n=== AreWeFastYet ({len(AWFY_BENCHMARKS)} ES6 benchmarks, median ms of {iters} iters after {warmup} warmup, lower is better) ===", flush=True)
    for eng, cmd in engines.items():
        print(f"  [{eng}] running...", flush=True)
        prelude = engine_prelude(eng)
        for name, mod_name, inner in AWFY_BENCHMARKS:
            code = (
                prelude
                + cjs_shim
                + f"var __suite = __cjsRequire('./{mod_name}');\n"
                + "var __bench = __suite.newInstance();\n"
                + f"for (var __w = 0; __w < {warmup}; __w++) {{ if (!__bench.innerBenchmarkLoop({inner})) throw new Error('verify failed'); }}\n"
                + "var __samples = [];\n"
                + f"for (var __k = 0; __k < {iters}; __k++) {{\n"
                + "  var __t0 = __benchNow();\n"
                + f"  if (!__bench.innerBenchmarkLoop({inner})) throw new Error('verify failed');\n"
                + "  __samples.push(__benchNow() - __t0);\n"
                + "}\n"
                + "print('__AWFY_MS__ ' + __samples.join(','));\n"
            )
            rc, out, err, timed_out = run_js(cmd, code, awfy_dir, timeout_s)
            if timed_out:
                results[eng][name] = {"ok": False, "error": f"TIMEOUT({timeout_s}s)"}
                print(f"    {name:14s} TIMEOUT({timeout_s}s)", flush=True)
                continue
            m = re.search(r"__AWFY_MS__\s+([0-9.,eE+-]+)", out)
            if rc != 0 or not m:
                first_err = (err.strip() or out.strip()).splitlines()
                msg = (first_err[0] if first_err else f"exit={rc}")[:90]
                results[eng][name] = {"ok": False, "error": msg}
                print(f"    {name:14s} FAIL: {msg}", flush=True)
                continue
            samples = [float(x) for x in m.group(1).split(",") if x]
            med = statistics.median(samples)
            results[eng][name] = {"ok": True, "ms": med, "samples": samples}
            print(f"    {name:14s} {med:8.2f} ms", flush=True)
    return names, results


def run_jetstream2(engines, timeout_s=75):
    js2_dir = SUITES_DIR / "jetstream2"
    results = {eng: {} for eng in engines}
    names = [p["name"] for p in JETSTREAM2_PLANS]

    det_rng_code = """
Math.random = (function() {
  var seed = 49734321;
  return function() {
    seed = ((seed + 0x7ed55d16) + (seed << 12)) & 0xffffffff;
    seed = ((seed ^ 0xc761c23c) ^ (seed >>> 19)) & 0xffffffff;
    seed = ((seed + 0x165667b1) + (seed << 5)) & 0xffffffff;
    seed = ((seed + 0xd3a2646c) ^ (seed << 9)) & 0xffffffff;
    seed = ((seed + 0xfd7046c5) + (seed << 3)) & 0xffffffff;
    seed = ((seed ^ 0xb55a4f09) ^ (seed >>> 16)) & 0xffffffff;
    return (seed & 0xfffffff) / 0x10000000;
  };
})();
"""
    print(f"\n=== JetStream 2.2 Modern JS ({len(JETSTREAM2_PLANS)} subtests, official score = 5000/ms geomean(first,worst,avg), higher is better) ===", flush=True)
    for eng, cmd in engines.items():
        print(f"  [{eng}] running...", flush=True)
        prelude = engine_prelude(eng)
        for plan in JETSTREAM2_PLANS:
            name = plan["name"]
            iters = plan["iterations"]
            worst = plan["worst"]
            loads = "\n".join(f"load({json.dumps(f)});" for f in plan["files"])
            rng_part = det_rng_code if plan.get("det_rng") else ""
            if plan.get("is_async"):
                runner = f"""
(async function() {{
  var __b = new Benchmark({iters});
  var __res = [];
  for (var __i = 0; __i < {iters}; __i++) {{
    var __t0 = __benchNow();
    await __b.runIteration();
    var __dt = __benchNow() - __t0;
    __res.push(__dt < 1 ? 1 : __dt);
  }}
  if (__b.validate) __b.validate();
  print('__JS2_TIMES__ ' + __res.join(','));
}})().catch(function(e) {{ print('__JS2_ERR__ ' + e); }});
"""
            else:
                runner = f"""
var __b = new Benchmark({iters});
var __res = [];
for (var __i = 0; __i < {iters}; __i++) {{
  if (__b.prepareForNextIteration) __b.prepareForNextIteration();
  var __t0 = __benchNow();
  __b.runIteration();
  var __dt = __benchNow() - __t0;
  __res.push(__dt < 1 ? 1 : __dt);
}}
if (__b.validate) __b.validate();
print('__JS2_TIMES__ ' + __res.join(','));
"""
            code = (
                prelude
                + "var isInBrowser = false;\n"
                + "if (typeof console === 'undefined') var console = { log: print, warn: print, error: print };\n"
                + "if (typeof performance === 'undefined') var performance = { now: __benchNow };\n"
                + "if (typeof readFile === 'undefined') var readFile = read;\n"
                + rng_part
                + loads + "\n"
                + runner
            )
            rc, out, err, timed_out = run_js(cmd, code, js2_dir, timeout_s)
            if timed_out:
                results[eng][name] = {"ok": False, "error": f"TIMEOUT({timeout_s}s)"}
                print(f"    {name:26s} TIMEOUT({timeout_s}s)", flush=True)
                continue
            m = re.search(r"__JS2_TIMES__\s+([0-9.,eE+-]+)", out)
            if rc != 0 or not m:
                first_err = (err.strip() or out.strip()).splitlines()
                msg = (first_err[0] if first_err else f"exit={rc}")[:90]
                results[eng][name] = {"ok": False, "error": msg}
                print(f"    {name:26s} FAIL: {msg}", flush=True)
                continue
            times = [max(1.0, float(x)) for x in m.group(1).split(",") if x]
            first_s = 5000.0 / times[0]
            rest = sorted(times[1:], reverse=True) if len(times) > 1 else [times[0]]
            wc = min(worst, len(rest))
            worst_s = 5000.0 / (sum(rest[:wc]) / wc)
            avg_s = 5000.0 / (sum(rest) / len(rest))
            score = geomean([first_s, worst_s, avg_s])
            results[eng][name] = {"ok": True, "score": score, "first": first_s, "worst": worst_s, "avg": avg_s}
            print(f"    {name:26s} {score:8.2f}  (first={first_s:.1f}, worst={worst_s:.1f}, avg={avg_s:.1f})", flush=True)
    return names, results


def print_awfy_table(names, results, engines):
    eng_list = list(engines.keys())
    print("\n## AreWeFastYet Results (median ms, lower is better)\n")
    hdr = "| Benchmark | " + " | ".join(eng_list) + " | lexjs / v8-jit | lexjs-t1 / lexjs |"
    sep = "| :--- | " + " | ".join(["---:"] * len(eng_list)) + " | ---: | ---: |"
    print(hdr)
    print(sep)
    for nm in names:
        row = [nm]
        for e in eng_list:
            r = results[e].get(nm, {})
            row.append(f"{r['ms']:.2f}" if r.get("ok") else r.get("error", "ERR")[:24])
        lx = results.get("lexjs", {}).get(nm, {})
        lt1 = results.get("lexjs-t1", {}).get(nm, {})
        v8 = results.get("v8-jit", {}).get(nm, {})
        row.append(f"{lx['ms'] / v8['ms']:.2f}x" if lx.get("ok") and v8.get("ok") and v8["ms"] > 0 else "-")
        row.append(f"{lt1['ms'] / lx['ms']:.2f}x" if lx.get("ok") and lt1.get("ok") and lx["ms"] > 0 else "-")
        print("| " + " | ".join(row) + " |")
    shared = [nm for nm in names if all(results[e].get(nm, {}).get("ok") for e in eng_list)]
    gms = {e: geomean([results[e][nm]["ms"] for nm in shared]) for e in eng_list}
    row = [f"**GEOMEAN ({len(shared)}/{len(names)} shared)**"]
    for e in eng_list:
        row.append(f"**{gms[e]:.2f}**")
    row.append(f"**{gms['lexjs'] / gms['v8-jit']:.2f}x**" if "lexjs" in gms and "v8-jit" in gms and gms["v8-jit"] > 0 else "-")
    row.append(f"**{gms['lexjs-t1'] / gms['lexjs']:.2f}x**" if "lexjs" in gms and "lexjs-t1" in gms and gms["lexjs"] > 0 else "-")
    print("| " + " | ".join(row) + " |")


def print_jetstream2_table(names, results, engines):
    eng_list = list(engines.keys())
    print("\n## JetStream 2.2 Modern JS Results (official score, higher is better)\n")
    hdr = "| Benchmark | " + " | ".join(eng_list) + " | lexjs / v8-jit | lexjs-t1 / lexjs |"
    sep = "| :--- | " + " | ".join(["---:"] * len(eng_list)) + " | ---: | ---: |"
    print(hdr)
    print(sep)
    for nm in names:
        row = [nm]
        for e in eng_list:
            r = results[e].get(nm, {})
            row.append(f"{r['score']:.2f}" if r.get("ok") else r.get("error", "ERR")[:28])
        lx = results.get("lexjs", {}).get(nm, {})
        lt1 = results.get("lexjs-t1", {}).get(nm, {})
        v8 = results.get("v8-jit", {}).get(nm, {})
        row.append(f"{100.0 * lx['score'] / v8['score']:.1f}%" if lx.get("ok") and v8.get("ok") and v8["score"] > 0 else "-")
        row.append(f"{100.0 * lt1['score'] / lx['score']:.1f}%" if lx.get("ok") and lt1.get("ok") and lx["score"] > 0 else "-")
        print("| " + " | ".join(row) + " |")
    shared = [nm for nm in names if all(results[e].get(nm, {}).get("ok") for e in eng_list)]
    gms = {e: geomean([results[e][nm]["score"] for nm in shared]) for e in eng_list}
    row = [f"**GEOMEAN ({len(shared)}/{len(names)} shared)**"]
    for e in eng_list:
        row.append(f"**{gms[e]:.2f}**")
    row.append(f"**{100.0 * gms['lexjs'] / gms['v8-jit']:.1f}%**" if "lexjs" in gms and "v8-jit" in gms and gms["v8-jit"] > 0 else "-")
    row.append(f"**{100.0 * gms['lexjs-t1'] / gms['lexjs']:.1f}%**" if "lexjs" in gms and "lexjs-t1" in gms and gms["lexjs"] > 0 else "-")
    print("| " + " | ".join(row) + " |")


def main():
    ap = argparse.ArgumentParser(description="Run SunSpider 1.0.2, Octane 2.0, AWFY & JetStream 2.2 across JS engines")
    ap.add_argument("--suite", choices=["all", "sunspider", "octane", "awfy", "jetstream2"], default="all")
    ap.add_argument("--engines", nargs="+", choices=["lexjs", "lexjs-t1", "quickjs", "v8-jitless", "v8-jit", "spidermonkey", "sm-jitless"])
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

    if args.suite in ("all", "awfy"):
        aw_names, aw_res = run_awfy(engines, timeout_s=args.oct_timeout)
        report["awfy"] = {"names": aw_names, "results": aw_res}
        print_awfy_table(aw_names, aw_res, engines)

    if args.suite in ("all", "jetstream2"):
        js2_names, js2_res = run_jetstream2(engines, timeout_s=args.oct_timeout)
        report["jetstream2"] = {"names": js2_names, "results": js2_res}
        print_jetstream2_table(js2_names, js2_res, engines)

    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    Path(args.out).write_text(json.dumps(report, indent=2))
    print(f"\nSaved JSON report to {args.out}", flush=True)


if __name__ == "__main__":
    main()
