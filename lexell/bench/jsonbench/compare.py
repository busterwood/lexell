#!/usr/bin/env python3
"""The JSONBench summary of a run.sh output directory: load and size, then each query's warm time (median and best of
the timed runs) for lexdb, PostgreSQL on one core (pg1) and with 4 processes (pg4), the ratios, and whether the
answers agree (md5 of the rows; q1's sorted, since it orders by a count with ties).

    python3 bench/jsonbench/compare.py OUTDIR SIZE

Writes OUTDIR/summary.md too.
"""
import math
import os
import sys

MODES = ("lexdb", "pg1", "pg4")


def load_runs(path):
    out = {}
    if not os.path.exists(path):
        return out
    for line in open(path):
        f = line.rstrip("\n").split("\t")
        if len(f) < 10:
            continue
        out[f[0]] = {"rows": int(f[1]), "med": float(f[2]), "min": float(f[3]), "cpu": float(f[5]),
                     "md5": f[8], "ok": f[9] == "ok"}
    return out


def load_load(path):
    if not os.path.exists(path):
        return None
    f = open(path).read().split("\t")
    return {"docs": int(f[0]), "load_ms": int(f[1]), "analyze_ms": int(f[2]), "sql_bytes": int(f[3] or 0),
            "disk_bytes": int(f[4])}


def geomean(xs):
    xs = [x for x in xs if x > 0]
    return math.exp(sum(math.log(x) for x in xs) / len(xs)) if xs else float("nan")


def gb(n):
    return "%.2f GB" % (n / 1e9)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    outdir, size = sys.argv[1], sys.argv[2]
    runs = {m: load_runs(os.path.join(outdir, m + ".tsv")) for m in MODES}
    loads = {"lexdb": load_load(os.path.join(outdir, "load-lexdb.tsv")),
             "pg": load_load(os.path.join(outdir, "load-pg.tsv"))}
    md = ["# JSONBench %sM documents: lexdb against PostgreSQL" % size, ""]

    md += ["| | lexdb | PostgreSQL |", "|---|---:|---:|"]
    lx, pg = loads["lexdb"], loads["pg"]
    def cell(d, k, fmt):
        return fmt(d[k]) if d else "-"
    md.append("| documents | %s | %s |" % (cell(lx, "docs", str), cell(pg, "docs", str)))
    md.append("| load (one COPY per file) | %s | %s |" % (cell(lx, "load_ms", lambda v: "%.1f s" % (v / 1000)),
                                                       cell(pg, "load_ms", lambda v: "%.1f s" % (v / 1000))))
    md.append("| VACUUM ANALYZE | %s | %s |" % (cell(lx, "analyze_ms", lambda v: "%.1f s" % (v / 1000)),
                                              cell(pg, "analyze_ms", lambda v: "%.1f s" % (v / 1000))))
    md.append("| pg_total_relation_size | %s | %s |" % (cell(lx, "sql_bytes", gb), cell(pg, "sql_bytes", gb)))
    md.append("| data directory on disk | %s | %s |" % (cell(lx, "disk_bytes", gb), cell(pg, "disk_bytes", gb)))
    md.append("")

    cold = os.path.basename(os.path.normpath(outdir)) == "out-cold"
    md += [("Disk-cold (server restarted and OS page cache dropped before every run)" if cold else "Warm") + ", ms: median of the timed runs (best in brackets). Ratio: lexdb / PostgreSQL (below 1 favours lexdb).", "",
           "| query | lexdb | pg1 | pg4 | lexdb / pg1 | lexdb / pg4 | rows | same answer |",
           "|---|---:|---:|---:|---:|---:|---:|---|"]
    names = sorted(set().union(*[r.keys() for r in runs.values()]), key=lambda q: int(q[1:]))
    r1, r4, totals = [], [], {m: 0.0 for m in MODES}
    for q in names:
        cells, same = [], []
        for m in MODES:
            r = runs[m].get(q)
            if r and r["ok"]:
                cells.append("%.1f (%.1f)" % (r["med"], r["min"]))
                totals[m] += r["med"]
            else:
                cells.append("error" if r else "-")
        lq, p1, p4 = (runs[m].get(q) for m in MODES)
        def ratio(a, b, acc):
            if a and b and a["ok"] and b["ok"] and b["med"] > 0:
                acc.append(a["med"] / b["med"])
                return "%.2f" % (a["med"] / b["med"])
            return "-"
        ref = p1 or p4
        agree = "-"
        if lq and ref and lq["ok"] and ref["ok"]:
            agree = "yes" if lq["md5"] == ref["md5"] else "**no**"
        rows = str(lq["rows"]) if lq else (str(ref["rows"]) if ref else "-")
        md.append("| %s | %s | %s | %s | %s | %s | %s | %s |" % (
            q.upper(), cells[0], cells[1], cells[2], ratio(lq, p1, r1), ratio(lq, p4, r4), rows, agree))
    md.append("| total | %.1f | %.1f | %.1f | %.2f | %.2f | | |" % (
        totals["lexdb"], totals["pg1"], totals["pg4"],
        totals["lexdb"] / totals["pg1"] if totals["pg1"] else float("nan"),
        totals["lexdb"] / totals["pg4"] if totals["pg4"] else float("nan")))
    md.append("| geomean of ratios | | | | %.2f | %.2f | | |" % (geomean(r1), geomean(r4)))
    text = "\n".join(md) + "\n"
    open(os.path.join(outdir, "summary.md"), "w").write(text)
    print(text, end="")


if __name__ == "__main__":
    main()
