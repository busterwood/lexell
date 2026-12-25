#!/usr/bin/env python3
"""Unified runner for LexJS v5 Mechanical-Sympathy Oracle Suite."""

import argparse
import json
import math
import os
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
SRC_C = HERE / "oracles.c"
BIN_C = HERE / "build" / "oracles_c"
SRC_JS = HERE / "oracles.js"
DEFAULT_LEXJS = REPO / "lexweb" / "out" / "lexjs-cli"

CATEGORIES = {
    "A1a": "Numeric/AsmJS",
    "A1b": "Numeric/AsmJS",
    "A3": "Numeric/AsmJS",
    "A6": "Numeric/AsmJS",
    "A9": "Numeric/AsmJS",
    "A10": "Numeric/AsmJS",
    "A13": "Numeric/AsmJS",
    "A18": "Numeric/AsmJS",
    "ORACLE2": "Numeric/AsmJS",
    "A2": "OOP/Calls/SR",
    "A7": "OOP/Calls/SR",
    "A12": "OOP/Calls/SR",
    "A14": "OOP/Calls/SR",
    "A14b": "OOP/Calls/SR",
    "A15": "OOP/Calls/SR",
    "A19": "OOP/Calls/SR",
    "A21": "OOP/Calls/SR",
    "A22": "OOP/Calls/SR",
    "ORACLE1": "OOP/Calls/SR",
    "A4": "Heap/GC/Megamorphic",
    "A5": "Heap/GC/Megamorphic",
    "A8": "Heap/GC/Megamorphic",
    "A11": "Heap/GC/Megamorphic",
    "A16": "Heap/GC/Megamorphic",
    "A17": "Heap/GC/Megamorphic",
    "A20": "Heap/GC/Megamorphic",
    "A23": "Heap/GC/Megamorphic",
    "A24": "Heap/GC/Megamorphic",
}

ORDER = [
    "A1a", "A1b", "A2", "A3", "A4", "A5", "A6", "A7", "A8", "A9",
    "A10", "A11", "A12", "A13", "A14", "A14b", "A15", "A16", "A17", "A18", "A19",
    "A20", "A21", "A22", "A23", "A24",
    "ORACLE1", "ORACLE2",
]


def ensure_c_oracle() -> None:
    BIN_C.parent.mkdir(parents=True, exist_ok=True)
    need_build = not BIN_C.exists() or SRC_C.stat().st_mtime > BIN_C.stat().st_mtime
    if need_build:
        cmd = [
            "gcc", "-O3", "-march=native", "-ffp-contract=off",
            "-o", str(BIN_C), str(SRC_C), "-lm",
        ]
        print(f"Building C oracle: {' '.join(cmd)}", file=sys.stderr)
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0:
            sys.stderr.write(res.stdout + res.stderr)
            sys.exit(res.returncode)


def parse_oracle_output(text: str) -> tuple[dict[str, tuple[float, int]], list[str]]:
    out: dict[str, tuple[float, int]] = {}
    stats: list[str] = []
    for line in text.splitlines():
        line = line.strip()
        if line.startswith("ORACLE "):
            parts = line.split()
            if len(parts) == 4:
                name = parts[1]
                ms = float(parts[2])
                chk = int(parts[3])
                out[name] = (ms, chk)
        elif line.startswith("STATS:"):
            stats.append(line)
    return out, stats


def run_engine(label: str, cmd: list[str]) -> tuple[dict[str, tuple[float, int]], list[str], float]:
    t0 = time.monotonic()
    res = subprocess.run(cmd, capture_output=True, text=True)
    wall = time.monotonic() - t0
    if res.returncode != 0:
        print(f"ERROR: {label} failed (rc={res.returncode}):", file=sys.stderr)
        sys.stderr.write(res.stdout + res.stderr)
        sys.exit(res.returncode)
    parsed, stats = parse_oracle_output(res.stdout)
    if not parsed:
        print(f"ERROR: {label} produced no ORACLE lines:\n{res.stdout}", file=sys.stderr)
        sys.exit(1)
    return parsed, stats, wall


def geomean(vals: list[float]) -> float:
    pos = [v for v in vals if v > 0.0]
    if not pos:
        return 0.0
    return math.exp(sum(math.log(v) for v in pos) / len(pos))


def main() -> None:
    ap = argparse.ArgumentParser(description="Run LexJS v5 Mechanical-Sympathy Oracle Suite")
    ap.add_argument("--filter", default="", help="Comma-separated oracle names (e.g. A14,ORACLE1)")
    ap.add_argument("--runs", type=int, default=3, help="Timed runs per oracle (median reported)")
    ap.add_argument("--lexjs-bin", default=str(DEFAULT_LEXJS), help="Path to lexjs-cli binary")
    ap.add_argument("--save", default="", help="Save JSON baseline/results to path")
    ap.add_argument("--compare", default="", help="Compare LexJS timings against saved JSON")
    ap.add_argument("--stats", action="store_true", help="Pass --stats to lexjs-cli and print JIT summary")
    args = ap.parse_args()

    ensure_c_oracle()

    lexjs_bin = Path(args.lexjs_bin)
    if not lexjs_bin.exists():
        print(f"ERROR: lexjs-cli not found at {lexjs_bin}", file=sys.stderr)
        sys.exit(1)

    c_cmd = [str(BIN_C), "--runs", str(args.runs)]
    if args.filter:
        c_cmd.append(args.filter)

    node_cmd = ["node", str(SRC_JS), "--runs", str(args.runs)]
    if args.filter:
        node_cmd.append(args.filter)

    cfg_expr = f"var __ORACLE_RUNS__={args.runs};"
    if args.filter:
        cfg_expr += f'var __ORACLE_FILTER__="{args.filter}";'
    lexjs_cmd = [str(lexjs_bin)]
    if args.stats:
        lexjs_cmd.append("--stats")
    lexjs_cmd += ["-e", cfg_expr, str(SRC_JS)]

    c_res, _, c_wall = run_engine("C", c_cmd)
    v8_res, _, v8_wall = run_engine("V8", node_cmd)
    lx_res, lx_stats, lx_wall = run_engine("LexJS", lexjs_cmd)

    names = [n for n in ORDER if n in c_res or n in v8_res or n in lx_res]
    if args.filter:
        wanted = set(x.strip() for x in args.filter.split(",") if x.strip())
        names = [n for n in names if n in wanted]

    compare_data = None
    if args.compare:
        with open(args.compare, "r", encoding="utf-8") as fh:
            compare_data = json.load(fh).get("oracles", {})

    mismatches: list[str] = []
    rows = []
    all_lx_c: list[float] = []
    all_lx_v8: list[float] = []
    cat_lx_c: dict[str, list[float]] = {}
    cat_lx_v8: dict[str, list[float]] = {}
    payload: dict[str, dict] = {}

    for name in names:
        c_ms, c_chk = c_res[name]
        v8_ms, v8_chk = v8_res[name]
        lx_ms, lx_chk = lx_res[name]
        if not (c_chk == v8_chk == lx_chk):
            mismatches.append(f"{name}: C={c_chk} V8={v8_chk} LexJS={lx_chk}")
        r_c = (lx_ms / c_ms) if c_ms > 0 else float("inf")
        r_v8 = (lx_ms / v8_ms) if v8_ms > 0 else float("inf")
        # Clamp tiny 0.0001ms floors only for geomean sanity when C rounds to 0.000
        if c_ms > 0:
            all_lx_c.append(r_c)
            cat_lx_c.setdefault(CATEGORIES[name], []).append(r_c)
        if v8_ms > 0:
            all_lx_v8.append(r_v8)
            cat_lx_v8.setdefault(CATEGORIES[name], []).append(r_v8)
        payload[name] = {
            "category": CATEGORIES[name],
            "c_ms": c_ms,
            "v8_ms": v8_ms,
            "lexjs_ms": lx_ms,
            "lexjs_over_c": r_c if math.isfinite(r_c) else None,
            "lexjs_over_v8": r_v8 if math.isfinite(r_v8) else None,
            "checksum": lx_chk,
        }
        delta_s = ""
        if compare_data and name in compare_data:
            old_ms = compare_data[name].get("lexjs_ms", 0.0)
            if old_ms > 0 and lx_ms > 0:
                sp = old_ms / lx_ms
                delta_s = f"{sp:.2f}x"
            else:
                delta_s = "-"
        rows.append((name, c_ms, v8_ms, lx_ms, r_c, r_v8, lx_chk, delta_s))

    # Print Markdown table
    if compare_data is not None:
        print("| Oracle | C (ms) | V8 (ms) | LexJS (ms) | LexJS/C | LexJS/V8 | Speedup | Checksum |")
        print("|---|---:|---:|---:|---:|---:|---:|---:|")
        for name, c_ms, v8_ms, lx_ms, r_c, r_v8, chk, delta_s in rows:
            print(f"| {name} | {c_ms:.2f} | {v8_ms:.2f} | {lx_ms:.2f} | {r_c:.2f}x | {r_v8:.2f}x | {delta_s} | {chk} |")
    else:
        print("| Oracle | C (ms) | V8 (ms) | LexJS (ms) | LexJS/C | LexJS/V8 | Checksum |")
        print("|---|---:|---:|---:|---:|---:|---:|")
        for name, c_ms, v8_ms, lx_ms, r_c, r_v8, chk, _ in rows:
            print(f"| {name} | {c_ms:.2f} | {v8_ms:.2f} | {lx_ms:.2f} | {r_c:.2f}x | {r_v8:.2f}x | {chk} |")

    print()
    print("| Summary | Count | Geomean LexJS/C | Geomean LexJS/V8 |")
    print("|---|---:|---:|---:|")
    print(f"| **ALL** | {len(names)} | **{geomean(all_lx_c):.2f}x** | **{geomean(all_lx_v8):.2f}x** |")
    for cat in ("Numeric/AsmJS", "OOP/Calls/SR", "Heap/GC/Megamorphic"):
        if cat in cat_lx_c:
            print(f"| {cat} | {len(cat_lx_c[cat])} | {geomean(cat_lx_c[cat]):.2f}x | {geomean(cat_lx_v8[cat]):.2f}x |")

    print()
    print(f"Wall time: C={c_wall:.2f}s  V8={v8_wall:.2f}s  LexJS={lx_wall:.2f}s  Total={c_wall + v8_wall + lx_wall:.2f}s")

    if lx_stats:
        for s in lx_stats:
            print(s)

    if args.save:
        out_path = Path(args.save)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        doc = {
            "runs": args.runs,
            "lexjs_bin": str(lexjs_bin),
            "wall_s": {"c": round(c_wall, 3), "v8": round(v8_wall, 3), "lexjs": round(lx_wall, 3)},
            "summary": {
                "count": len(names),
                "geomean_lexjs_over_c": round(geomean(all_lx_c), 4),
                "geomean_lexjs_over_v8": round(geomean(all_lx_v8), 4),
                "categories": {
                    cat: {
                        "count": len(cat_lx_c[cat]),
                        "geomean_lexjs_over_c": round(geomean(cat_lx_c[cat]), 4),
                        "geomean_lexjs_over_v8": round(geomean(cat_lx_v8[cat]), 4),
                    }
                    for cat in ("Numeric/AsmJS", "OOP/Calls/SR", "Heap/GC/Megamorphic")
                    if cat in cat_lx_c
                },
            },
            "oracles": payload,
        }
        with open(out_path, "w", encoding="utf-8") as fh:
            json.dump(doc, fh, indent=2)
        print(f"Saved: {out_path}")

    if mismatches:
        print("\nCHECKSUM MISMATCHES:", file=sys.stderr)
        for m in mismatches:
            print("  " + m, file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
