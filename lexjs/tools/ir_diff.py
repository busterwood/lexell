#!/usr/bin/env python3
"""Diff two LexJS --ir-summary JSONL dumps."""
import json
import sys

TOTAL_KEYS = ("hotB", "coldB", "nodes", "spills", "gcSlots", "hoisted", "bceElim", "noBounds", "inlined", "srKilled", "deopts")
RANK_KEYS = ("spills", "hotB", "coldB", "deopts", "hoisted", "bceElim")

def load(path):
    meta = {"hotStart": 0, "hotKB": 0, "coldKB": 0}
    fns = {}
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            r = json.loads(line)
            if r.get("id") == -1 and r.get("name") == "__meta__":
                meta = r
            else:
                fns[r["id"]] = r
    return meta, fns

def fmt_delta(b, a):
    d = a - b
    return f"{b} -> {a} ({d:+d})"

def main():
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} <before.jsonl> <after.jsonl>", file=sys.stderr)
        sys.exit(2)
    bm, bf = load(sys.argv[1])
    am, af = load(sys.argv[2])
    print("=== LexJS IR Diff ===")
    hs_b, hs_a = bm.get("hotStart", 0), am.get("hotStart", 0)
    hs_flag = "  ⚠️ hotStart shifted!" if hs_b != hs_a else ""
    print(f"  hotStart : {fmt_delta(hs_b, hs_a)}{hs_flag}")
    print(f"  hotKB    : {fmt_delta(bm.get('hotKB', 0), am.get('hotKB', 0))}")
    print(f"  coldKB   : {fmt_delta(bm.get('coldKB', 0), am.get('coldKB', 0))}")
    print(f"  fns      : {fmt_delta(len(bf), len(af))}")
    b_l2 = sum(1 for r in bf.values() if r.get("tier") == "L2")
    a_l2 = sum(1 for r in af.values() if r.get("tier") == "L2")
    b_t1 = sum(1 for r in bf.values() if r.get("tier") == "T1")
    a_t1 = sum(1 for r in af.values() if r.get("tier") == "T1")
    b_rej = sum(1 for r in bf.values() if r.get("reject") and r.get("tier") != "L2")
    a_rej = sum(1 for r in af.values() if r.get("reject") and r.get("tier") != "L2")
    print(f"  L2/T1/rej: {b_l2}/{b_t1}/{b_rej} -> {a_l2}/{a_t1}/{a_rej} ({a_l2-b_l2:+d}/{a_t1-b_t1:+d}/{a_rej-b_rej:+d})")
    for k in TOTAL_KEYS:
        bv = sum(r.get(k, 0) for r in bf.values())
        av = sum(r.get(k, 0) for r in af.values())
        if k in ("hotB", "coldB"):
            continue
        print(f"  {k:<9}: {fmt_delta(bv, av)}")

    diffs = []
    all_ids = sorted(set(bf) | set(af))
    for fid in all_ids:
        br = bf.get(fid, {})
        ar = af.get(fid, {})
        name = ar.get("name") or br.get("name") or "<anon>"
        parts = []
        score = 0
        for k in RANK_KEYS:
            bv, av = br.get(k, 0), ar.get(k, 0)
            d = av - bv
            if d != 0:
                w = 1 if k in ("hotB", "coldB") else 50
                score = max(score, abs(d) * w)
                parts.append(f"{k}:{d:+d}")
        if parts or br.get("tier") != ar.get("tier") or br.get("reject") != ar.get("reject"):
            tier_s = ""
            if br.get("tier") != ar.get("tier"):
                tier_s = f" tier:{br.get('tier','-')}->{ar.get('tier','-')}"
            rej_s = f" rej:{ar.get('reject')}" if br.get("reject") != ar.get("reject") and ar.get("reject") else ""
            diffs.append((score + (100 if tier_s else 0), fid, name, " ".join(parts) + tier_s + rej_s))
    diffs.sort(key=lambda x: (-x[0], x[1]))
    print(f"\nTop {min(15, len(diffs))} changed functions:")
    if not diffs:
        print("  (none - exact 0-diff)")
    for _, fid, name, msg in diffs[:15]:
        print(f"  fn#{fid:<4d} {name:<32s} {msg}")

if __name__ == "__main__":
    main()
