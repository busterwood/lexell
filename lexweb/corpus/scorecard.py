#!/usr/bin/env python3
"""
lexweb-corpus CI Scorecard & Hard Mechanical Gate Enforcer.

Enforces all 6 Hard Mechanical CI Gates:
  1. Tier-1 Content Tab RSS                  <= 16 MiB peak
  2. Tier-2/SPA Hydrated Tab RSS             <= 48 MiB peak (and per-site manifest cap)
  3. Unfocused Background Tab RSS (30s blur) <= 10 MiB resident
  4. Cold Layout + Display-List Emit         <= 16 ms (T1) / <= 50 ms (T2/T3/T4)
  5. Quiescent CPU Wakeups                   == 0 wakeups/sec
  6. Core Engine Source Budget               <= 70,000 LOC (lexweb/{shell,net,dom,css,js}/*.lxl)

Usage:
  python3 lexweb/corpus/scorecard.py --loc-only
  python3 lexweb/corpus/scorecard.py --gate gate1 --results /path/to/results.json
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

CORPUS_DIR = Path(__file__).resolve().parent
LEXWEB_DIR = CORPUS_DIR.parent
MANIFEST_PATH = CORPUS_DIR / "sites_top50.json"

CORE_SUBSYSTEMS = ("shell", "net", "dom", "css", "js")

# Hard Mechanical CI Gate Limits (Section 2)
CAP_T1_RSS_MIB = 16.0
CAP_SPA_RSS_MIB = 48.0
CAP_BG_RSS_MIB = 10.0
CAP_T1_LAYOUT_MS = 16.0
CAP_T2_LAYOUT_MS = 50.0
CAP_QUIESCENT_WAKEUPS = 0.0
CAP_CORE_LOC = 70_000

GATE_MAX_TIER = {
    "gate0": 0,
    "gate1": 1,
    "gate2": 2,
    "gate3": 3,
    "gate4": 4,
}


# ---------------------------------------------------------------------------
# Gate 6: Core Engine LOC Budget Audit
# ---------------------------------------------------------------------------


def is_test_lxl(path: Path) -> bool:
    name = path.name.lower()
    if name.endswith("_test.lxl") or name.startswith("test_"):
        return True
    parts = {p.lower() for p in path.parts}
    return "tests" in parts or "test" in parts


def count_core_loc(lexweb_root: Path = LEXWEB_DIR) -> Tuple[int, Dict[str, Tuple[int, int]]]:
    """
    Count non-test `.lxl` source lines across lexweb/{shell,net,dom,css,js}.
    Returns (total_loc, {subsystem: (file_count, loc)}).
    """
    breakdown: Dict[str, Tuple[int, int]] = {}
    total_loc = 0

    for sub in CORE_SUBSYSTEMS:
        sub_dir = lexweb_root / sub
        files = 0
        lines = 0
        if sub_dir.is_dir():
            for lxl in sorted(sub_dir.rglob("*.lxl")):
                if is_test_lxl(lxl):
                    continue
                files += 1
                with lxl.open("r", encoding="utf-8", errors="replace") as fh:
                    lines += sum(1 for _ in fh)
        breakdown[sub] = (files, lines)
        total_loc += lines

    return total_loc, breakdown


def render_loc_table(total_loc: int, breakdown: Dict[str, Tuple[int, int]]) -> str:
    pct = (total_loc / CAP_CORE_LOC) * 100.0 if CAP_CORE_LOC else 0.0
    status = "PASS" if total_loc <= CAP_CORE_LOC else "FAIL"
    rows = [
        "### Core Engine Source Budget (`lexweb/{shell,net,dom,css,js}/*.lxl`)",
        "",
        f"| Subsystem | `.lxl` Files | Non-Test LOC | Share of {CAP_CORE_LOC // 1000}k Cap |",
        "| --- | ---: | ---: | ---: |",
    ]
    for sub in CORE_SUBSYSTEMS:
        fcount, loc = breakdown[sub]
        share = (loc / CAP_CORE_LOC) * 100.0
        rows.append(f"| `lexweb/{sub}` | {fcount} | {loc:,} | {share:.1f}% |")
    rows.append(
        f"| **TOTAL** | **{sum(v[0] for v in breakdown.values())}** | "
        f"**{total_loc:,} / {CAP_CORE_LOC:,}** | **{pct:.1f}% ({status})** |"
    )
    return "\n".join(rows)


# ---------------------------------------------------------------------------
# Gate Evaluation
# ---------------------------------------------------------------------------


def load_manifest(manifest_path: Path) -> Dict[str, Dict[str, Any]]:
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    sites = data["sites"] if isinstance(data, dict) else data
    return {s["slug"]: s for s in sites}


def _max_or_none(vals: List[float]) -> Optional[float]:
    return max(vals) if vals else None


def extract_metrics(results: Dict[str, Any], manifest: Dict[str, Dict[str, Any]]) -> Dict[str, Any]:
    """Normalize both summary-level metrics and per-site result arrays."""
    site_entries = results.get("sites", [])
    if isinstance(site_entries, dict):
        site_entries = [{"slug": k, **v} for k, v in site_entries.items()]

    t1_rss: List[float] = []
    spa_rss: List[float] = []
    bg_rss: List[float] = []
    t1_layout: List[float] = []
    t2_layout: List[float] = []
    wakeups: List[float] = []
    site_failures: List[str] = []

    for entry in site_entries:
        slug = entry.get("slug", "unknown")
        meta = manifest.get(slug, {})
        tier = int(entry.get("tier", meta.get("tier", 1)))
        rss_cap = float(meta.get("rss_cap_mib", CAP_T1_RSS_MIB if tier == 1 else CAP_SPA_RSS_MIB))
        lay_cap = float(meta.get("layout_cap_ms", CAP_T1_LAYOUT_MS if tier == 1 else CAP_T2_LAYOUT_MS))

        rss = entry.get("peak_rss_mib")
        if rss is not None:
            rss_f = float(rss)
            if tier == 1:
                t1_rss.append(rss_f)
            else:
                spa_rss.append(rss_f)
            if rss_f > rss_cap:
                site_failures.append(f"{slug} (T{tier}): RSS {rss_f:.2f} MiB > {rss_cap:.0f} MiB cap")

        bg = entry.get("background_rss_mib")
        if bg is not None:
            bg_f = float(bg)
            bg_rss.append(bg_f)
            if bg_f > CAP_BG_RSS_MIB:
                site_failures.append(f"{slug} (T{tier}): Background RSS {bg_f:.2f} MiB > {CAP_BG_RSS_MIB:.0f} MiB")

        lay = entry.get("cold_layout_ms")
        if lay is not None:
            lay_f = float(lay)
            if tier == 1:
                t1_layout.append(lay_f)
            else:
                t2_layout.append(lay_f)
            if lay_f > lay_cap:
                site_failures.append(f"{slug} (T{tier}): Cold layout {lay_f:.2f} ms > {lay_cap:.0f} ms cap")

        wk = entry.get("quiescent_wakeups_per_sec")
        if wk is not None:
            wk_f = float(wk)
            wakeups.append(wk_f)
            if wk_f > CAP_QUIESCENT_WAKEUPS:
                site_failures.append(f"{slug} (T{tier}): Idle wakeups {wk_f:.2f}/s != 0")

        if entry.get("crashed") or entry.get("layout_pass") is False:
            site_failures.append(f"{slug} (T{tier}): layout_pass=False or crashed")

    def pick(key: str, derived: Optional[float]) -> Optional[float]:
        if key in results and results[key] is not None:
            return float(results[key])
        return derived

    return {
        "tier1_peak_rss_mib": pick("tier1_peak_rss_mib", _max_or_none(t1_rss)),
        "spa_peak_rss_mib": pick(
            "spa_peak_rss_mib",
            pick("tier2_peak_rss_mib", _max_or_none(spa_rss)),
        ),
        "background_tab_rss_mib": pick("background_tab_rss_mib", _max_or_none(bg_rss)),
        "tier1_cold_layout_ms": pick("tier1_cold_layout_ms", _max_or_none(t1_layout)),
        "tier2_cold_layout_ms": pick("tier2_cold_layout_ms", _max_or_none(t2_layout)),
        "quiescent_wakeups_per_sec": pick("quiescent_wakeups_per_sec", _max_or_none(wakeups)),
        "site_count": len(site_entries),
        "site_failures": site_failures,
    }


def evaluate_gate(
    gate: str,
    results: Dict[str, Any],
    manifest: Dict[str, Dict[str, Any]],
    total_loc: int,
) -> Tuple[bool, List[Dict[str, str]], List[str]]:
    max_tier = GATE_MAX_TIER[gate]
    m = extract_metrics(results, manifest)

    rows: List[Dict[str, str]] = []
    all_pass = True

    def add_check(
        num: str,
        name: str,
        threshold: str,
        value: Optional[float],
        unit: str,
        active: bool,
        passed_fn,
    ) -> None:
        nonlocal all_pass
        if not active:
            rows.append(
                {
                    "num": num,
                    "gate": name,
                    "threshold": threshold,
                    "measured": "N/A" if value is None else f"{value:.2f} {unit}",
                    "status": "SKIP (inactive)",
                }
            )
            return
        if value is None:
            all_pass = False
            rows.append(
                {
                    "num": num,
                    "gate": name,
                    "threshold": threshold,
                    "measured": "MISSING",
                    "status": "FAIL",
                }
            )
            return
        ok = bool(passed_fn(value))
        if not ok:
            all_pass = False
        rows.append(
            {
                "num": num,
                "gate": name,
                "threshold": threshold,
                "measured": f"{value:.2f} {unit}" if unit != "LOC" else f"{int(value):,} LOC",
                "status": "PASS" if ok else "FAIL",
            }
        )

    # Gate 1: Tier-1 Content Tab RSS <= 16 MiB
    add_check(
        "1",
        "Tier-1 Content Tab RSS (peak)",
        f"<= {CAP_T1_RSS_MIB:.0f} MiB",
        m["tier1_peak_rss_mib"],
        "MiB",
        active=(max_tier >= 1),
        passed_fn=lambda v: v <= CAP_T1_RSS_MIB,
    )
    # Gate 2: Tier-2 / Hydrated SPA Tab RSS <= 48 MiB
    add_check(
        "2",
        "Tier-2 / Hydrated SPA Tab RSS (peak)",
        f"<= {CAP_SPA_RSS_MIB:.0f} MiB",
        m["spa_peak_rss_mib"],
        "MiB",
        active=(max_tier >= 2),
        passed_fn=lambda v: v <= CAP_SPA_RSS_MIB,
    )
    # Gate 3: Unfocused Background Tab RSS (30s blur trim) <= 10 MiB
    add_check(
        "3",
        "Unfocused Background Tab RSS (30s blur)",
        f"<= {CAP_BG_RSS_MIB:.0f} MiB",
        m["background_tab_rss_mib"],
        "MiB",
        active=(max_tier >= 1 or m["background_tab_rss_mib"] is not None),
        passed_fn=lambda v: v <= CAP_BG_RSS_MIB,
    )
    # Gate 4a: Cold Layout + Display-List Emit (T1 <= 16 ms)
    add_check(
        "4a",
        "Cold Layout + Display-List Emit (Tier 1)",
        f"<= {CAP_T1_LAYOUT_MS:.0f} ms",
        m["tier1_cold_layout_ms"],
        "ms",
        active=(max_tier >= 1),
        passed_fn=lambda v: v <= CAP_T1_LAYOUT_MS,
    )
    # Gate 4b: Cold Layout + Display-List Emit (T2/SPA <= 50 ms)
    add_check(
        "4b",
        "Cold Layout + Display-List Emit (Tier 2+)",
        f"<= {CAP_T2_LAYOUT_MS:.0f} ms",
        m["tier2_cold_layout_ms"],
        "ms",
        active=(max_tier >= 2),
        passed_fn=lambda v: v <= CAP_T2_LAYOUT_MS,
    )
    # Gate 5: Quiescent CPU Wakeups == 0 / sec
    add_check(
        "5",
        "Quiescent CPU Wakeups",
        "== 0 / sec",
        m["quiescent_wakeups_per_sec"],
        "wakeups/s",
        active=(max_tier >= 1 or m["quiescent_wakeups_per_sec"] is not None),
        passed_fn=lambda v: v == 0.0,
    )
    # Gate 6: Core Engine Source Budget <= 70,000 LOC (always active on every gate!)
    add_check(
        "6",
        "Core Engine Source Budget",
        f"<= {CAP_CORE_LOC:,} LOC",
        float(total_loc),
        "LOC",
        active=True,
        passed_fn=lambda v: v <= CAP_CORE_LOC,
    )

    if m["site_failures"]:
        all_pass = False

    return all_pass, rows, m["site_failures"]


def render_scorecard_markdown(
    gate: str,
    passed: bool,
    rows: List[Dict[str, str]],
    site_failures: List[str],
    total_loc: int,
    breakdown: Dict[str, Tuple[int, int]],
) -> str:
    verdict = "PASS" if passed else "FAIL"
    lines = [
        f"## LexWeb CI Scorecard — `{gate}` — **{verdict}**",
        "",
        "| # | Mechanical CI Gate | Threshold | Measured | Status |",
        "| --- | --- | --- | ---: | --- |",
    ]
    for r in rows:
        lines.append(
            f"| {r['num']} | {r['gate']} | {r['threshold']} | {r['measured']} | **{r['status']}** |"
        )
    if site_failures:
        lines.append("")
        lines.append("### Per-Site Gate Violations")
        for f in site_failures:
            lines.append(f"- {f}")
    lines.append("")
    lines.append(render_loc_table(total_loc, breakdown))
    return "\n".join(lines)


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="LexWeb Hard Mechanical CI Gate Scorecard"
    )
    parser.add_argument(
        "--loc-only",
        action="store_true",
        help="Audit core engine LOC budget (lexweb/{shell,net,dom,css,js}/*.lxl) and exit",
    )
    parser.add_argument(
        "--gate",
        choices=("gate0", "gate1", "gate2", "gate3", "gate4"),
        default=None,
        help="Phase gate to evaluate",
    )
    parser.add_argument(
        "--results",
        type=Path,
        default=None,
        help="Path to JSON benchmark results file",
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=MANIFEST_PATH,
        help="Path to sites_top50.json",
    )
    parser.add_argument(
        "--lexweb-root",
        type=Path,
        default=LEXWEB_DIR,
        help="Path to lexweb/ source directory",
    )
    args = parser.parse_args(argv)

    total_loc, breakdown = count_core_loc(args.lexweb_root)

    if args.loc_only:
        print(render_loc_table(total_loc, breakdown))
        return 0 if total_loc <= CAP_CORE_LOC else 1

    if not args.gate:
        parser.error("either --loc-only or --gate <gate0..gate4> is required")

    results: Dict[str, Any] = {}
    if args.results is not None:
        if not args.results.exists():
            print(f"Error: results file not found: {args.results}", file=sys.stderr)
            return 1
        results = json.loads(args.results.read_text(encoding="utf-8"))
    elif args.gate != "gate0":
        parser.error(f"--results <json> is required for {args.gate}")

    manifest = load_manifest(args.manifest)
    passed, rows, site_failures = evaluate_gate(args.gate, results, manifest, total_loc)
    print(render_scorecard_markdown(args.gate, passed, rows, site_failures, total_loc, breakdown))
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
