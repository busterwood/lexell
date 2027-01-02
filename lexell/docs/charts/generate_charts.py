#!/usr/bin/env python3
"""Generate clean, self-contained light and dark SVG benchmark charts for GitHub Markdown.

All figures come from the fixed 3.8 GHz (cpu-boost off, LXL_HASH_SEED=42) measurements
documented in PERFORMANCE.md, LEXDB.md, lexell/docs/lexdb/performance.md, and
lexell/docs/lexdb/property-graphs.md.

SVGs avoid <foreignObject>, external fonts, and <script> so they render reliably
under GitHub's strict image CSP in both light and dark themes via <picture>.
"""
from html import escape
from pathlib import Path

OUT_DIR = Path(__file__).resolve().parent
FONT = "system-ui, -apple-system, 'Segoe UI', Helvetica, Arial, sans-serif"

THEMES = {
    "light": {
        "bg": "#ffffff",
        "panel": "#f6f8fa",
        "border": "#d0d7de",
        "grid": "#e5e9ef",
        "title": "#1f2328",
        "sub": "#59636e",
        "label": "#1f2328",
        "val": "#1f2328",
        "val_muted": "#59636e",
        "lex": "#0969da",       # primary Lexell/LexDB blue
        "lex_cold": "#1a7f37",  # secondary highlight green
        "peer1": "#6e7781",     # neutral slate (PG / Go / Rust)
        "peer2": "#bf8700",     # amber (Node.js / DuckPGQ)
        "peer3": "#8250df",     # purple (Kuzu)
        "peer4": "#cf222e",     # coral/red (Neo4j)
        "badge_bg": "#ddf4ff",
        "badge_fg": "#0550ae",
    },
    "dark": {
        "bg": "#0d1117",
        "panel": "#161b22",
        "border": "#30363d",
        "grid": "#21262d",
        "title": "#e6edf3",
        "sub": "#8b949e",
        "label": "#e6edf3",
        "val": "#e6edf3",
        "val_muted": "#8b949e",
        "lex": "#58a6ff",
        "lex_cold": "#3fb950",
        "peer1": "#8b949e",
        "peer2": "#d29922",
        "peer3": "#bc8cff",
        "peer4": "#f85149",
        "badge_bg": "#1f3a5f",
        "badge_fg": "#79c0ff",
    },
}


def svg_wrap(w: int, h: int, body: str, t: dict) -> str:
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" '
        f'viewBox="0 0 {w} {h}" role="img">\n'
        f'  <rect x="0.5" y="0.5" width="{w-1}" height="{h-1}" rx="10" '
        f'fill="{t["bg"]}" stroke="{t["border"]}" stroke-width="1"/>\n'
        f'{body}\n'
        f'</svg>\n'
    )


def text_el(x, y, s, size=12, fill="#000", weight="400", anchor="start"):
    return (
        f'  <text x="{x:.1f}" y="{y:.1f}" font-family="{FONT}" '
        f'font-size="{size}" font-weight="{weight}" fill="{fill}" '
        f'text-anchor="{anchor}">{escape(s)}</text>'
    )


def draw_legend(items, x, y, t):
    parts = []
    cx = x
    for label, color in items:
        parts.append(f'  <rect x="{cx:.1f}" y="{y-9:.1f}" width="11" height="11" rx="2.5" fill="{color}"/>')
        parts.append(text_el(cx + 16, y, label, size=11.5, fill=t["sub"], weight="500"))
        cx += 28 + len(label) * 6.5
    return "\n".join(parts)


def make_http_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 446
    groups = [
        ("HTTP/1.1 (10 clients)", [("Lexell", 169.0, t["lex"]), ("Rust hyper", 160.4, t["peer3"]), ("Node.js", 104.9, t["peer2"]), ("Go net/http", 89.1, t["peer1"])], "1.90× Go · 1.61× Node · 1.05× Rust"),
        ("HTTP/1.1 (100 clients)", [("Lexell", 172.7, t["lex"]), ("Rust hyper", 160.7, t["peer3"]), ("Node.js", 105.7, t["peer2"]), ("Go net/http", 87.6, t["peer1"])], "1.97× Go · 1.63× Node · 1.07× Rust"),
        ("HTTP/2 h2c (10×10)", [("Lexell", 245.0, t["lex"]), ("Rust hyper", 244.3, t["peer3"]), ("Node.js", 79.0, t["peer2"]), ("Go net/http", 37.7, t["peer1"])], "6.50× Go · 3.10× Node · 1.00× Rust"),
        ("HTTP/2 TLS 1.3 (10×10)", [("Lexell", 228.4, t["lex"]), ("Rust hyper", 228.0, t["peer3"]), ("Node.js", 67.7, t["peer2"]), ("Go net/http", 36.6, t["peer1"])], "6.23× Go · 3.38× Node · 1.00× Rust"),
        ("HTTP/3 QUIC (1×100)", [("Lexell", 130.6, t["lex"]), ("Rust h3", 130.2, t["peer3"]), ("Go quic-go", 87.6, t["peer1"])], "1.49× Go · 1.00× Rust h3"),
        ("HTTP/3 QUIC (10×10)", [("Lexell", 181.4, t["lex"]), ("Rust h3", 167.5, t["peer3"]), ("Go quic-go", 71.9, t["peer1"])], "2.52× Go · 1.08× Rust h3"),
    ]
    max_val = 270.0
    left = 172
    right = 590
    bar_span = right - left
    parts = [
        text_el(22, 30, "Lexell HTTP/1.1, HTTP/2 & HTTP/3 Throughput vs Rust, Go & Node.js", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Requests/sec (thousands) on 1 core at fixed 3.8 GHz — higher is better · H2 TLS RSS: Lexell 6.0 MB vs Rust 7.6 MB vs Node 164.5 MB", size=11.5, fill=t["sub"]),
        draw_legend([("Lexell (native -O)", t["lex"]), ("Rust (hyper / quinn-h3)", t["peer3"]), ("Node.js 26.13", t["peer2"]), ("Go 1.27", t["peer1"])], 22, 70, t),
    ]
    top = 86
    bottom = 412
    for tick in [0, 50, 100, 150, 200, 250]:
        tx = left + (tick / max_val) * bar_span
        parts.append(f'  <line x1="{tx:.1f}" y1="{top-4}" x2="{tx:.1f}" y2="{bottom}" stroke="{t["grid"]}" stroke-width="1"/>')
        parts.append(text_el(tx, bottom + 16, f"{tick}k", size=10.5, fill=t["sub"], anchor="middle"))

    y = top + 6
    for gname, bars, note in groups:
        bh = 9.0
        gap = 2.5
        gh = len(bars) * bh + (len(bars) - 1) * gap
        parts.append(text_el(left - 12, y + gh / 2 + 4, gname, size=12, fill=t["label"], weight="600", anchor="end"))
        for idx, (sname, val, col) in enumerate(bars):
            by = y + idx * (bh + gap)
            bw = max(2.0, (val / max_val) * bar_span)
            parts.append(f'  <rect x="{left:.1f}" y="{by:.1f}" width="{bw:.1f}" height="{bh:.1f}" rx="2.5" fill="{col}"/>')
            parts.append(text_el(left + bw + 6, by + bh - 1.0, f"{val:.1f}k", size=10.0, fill=t["val"] if idx == 0 else t["val_muted"], weight="600" if idx == 0 else "400"))
        parts.append(text_el(w - 20, y + gh / 2 + 4, note, size=10.0, fill=t["badge_fg"], weight="600", anchor="end"))
        y += gh + 14
        if gname != groups[-1][0]:
            parts.append(f'  <line x1="20" y1="{y-7:.1f}" x2="{w-20}" y2="{y-7:.1f}" stroke="{t["grid"]}" stroke-width="1" stroke-dasharray="3,3"/>')

    return svg_wrap(w, h, "\n".join(parts), t)


def make_compile_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 270
    parts = [
        text_el(22, 30, "Lexell vs Rust — Compile Time & Executable Size", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Native -O builds at fixed 3.8 GHz — lower is better · Compiler self-build: 1.62 s (4.80 MB / 4.69 MB stripped / 4.36 MB -Os)", size=11.5, fill=t["sub"]),
        draw_legend([("Lexell (lxlc)", t["lex"]), ("Rust 1.100.1 (cargo)", t["peer1"])], 22, 70, t),
    ]

    panels = [
        (
            22, 84, 388, 166,
            "Compile Time (ms, lower is better)",
            [
                ("Hello world", 26.0, 52.4, "2.0× faster", 80.0),
                ("9-program suite", 241.5, 4480.0, "18.6× faster", 4700.0),
            ],
            lambda v: f"{v:,.0f} ms" if v >= 1000 else f"{v:.1f} ms",
        ),
        (
            430, 84, 388, 166,
            "Executable Size (KB, lower is better)",
            [
                ("Hello world", 22, 330, "15.0× smaller", 380.0),
                ("9 programs total", 228, 551, "2.4× smaller", 620.0),
            ],
            lambda v: f"{v:,.0f} KB",
        ),
    ]

    for px, py, pw, ph, ptitle, rows, fmt in panels:
        parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
        parts.append(text_el(px + 14, py + 22, ptitle, size=12.5, fill=t["title"], weight="600"))
        ry = py + 44
        bar_x = px + 112
        bar_w = pw - 210
        for label, lv, rv, badge, scale in rows:
            parts.append(text_el(bar_x - 10, ry + 16, label, size=11.5, fill=t["label"], weight="600", anchor="end"))
            # Lexell bar
            lw = max(4.0, (lv / scale) * bar_w)
            parts.append(f'  <rect x="{bar_x:.1f}" y="{ry:.1f}" width="{lw:.1f}" height="13" rx="3" fill="{t["lex"]}"/>')
            parts.append(text_el(bar_x + lw + 6, ry + 10.5, fmt(lv), size=11, fill=t["val"], weight="700"))
            # Rust bar
            rw = max(4.0, (rv / scale) * bar_w)
            parts.append(f'  <rect x="{bar_x:.1f}" y="{ry+17:.1f}" width="{rw:.1f}" height="13" rx="3" fill="{t["peer1"]}"/>')
            parts.append(text_el(bar_x + rw + 6, ry + 27.5, fmt(rv), size=11, fill=t["val_muted"]))
            # Badge
            parts.append(text_el(px + pw - 12, ry + 10.5, badge, size=10.5, fill=t["badge_fg"], weight="700", anchor="end"))
            ry += 56

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexdb_olap_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 382
    parts = [
        text_el(22, 30, "LexDB vs PostgreSQL 18.6 — Analytics Warm & True Disk-Cold", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Total suite wall time in seconds (4 physical cores; Social Graph and JSONBench 1 core; fixed 3.8 GHz, no MVs) — lower is better", size=11.5, fill=t["sub"]),
        draw_legend([("LexDB", t["lex"]), ("PostgreSQL 18.6 (4 proc)", t["peer1"])], 22, 70, t),
    ]

    panels = [
        (
            22, 84, 388, 278,
            "Warm Cache (seconds, lower is better)",
            [
                ("TPC-H SF1 (22q)", 4.51, 8.93, "1.98× faster", 12.2),
                ("ClickBench 1M (43q)", 4.96, 11.47, "2.31× faster", 12.2),
                ("35 Analytic (1M)", 3.40, 4.86, "1.64× geomean", 12.2),
                ("JSONBench 1M (5q, 1c)", 0.84, 1.98, "2.37× faster", 12.2),
            ],
        ),
        (
            430, 84, 388, 278,
            "True Disk-Cold (drop_caches=3 per trial)",
            [
                ("TPC-H SF1 (22q)", 13.53, 39.86, "2.95× faster", 42.0),
                ("ClickBench 1M (43q)", 19.83, 21.83, "1.10× faster", 42.0),
                ("Social Graph (11q, 1c)", 0.84, 8.15, "9.68× faster", 42.0),
                ("JSONBench 1M (5q, 1c)", 3.20, 21.21, "6.62× faster", 42.0),
            ],
        ),
    ]

    for px, py, pw, ph, ptitle, rows in panels:
        parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
        parts.append(text_el(px + 14, py + 22, ptitle, size=12.5, fill=t["title"], weight="600"))
        bar_x = px + 138
        bar_w = pw - 214
        ry = py + 44
        for label, lv, pv, badge, scale in rows:
            parts.append(text_el(bar_x - 10, ry + 13, label, size=11, fill=t["label"], weight="600", anchor="end"))
            parts.append(text_el(bar_x - 10, ry + 27, badge, size=10, fill=t["badge_fg"], weight="600", anchor="end"))
            lw = max(4.0, (lv / scale) * bar_w)
            pw_bar = max(4.0, (pv / scale) * bar_w)
            parts.append(f'  <rect x="{bar_x:.1f}" y="{ry:.1f}" width="{lw:.1f}" height="13" rx="3" fill="{t["lex"]}"/>')
            parts.append(text_el(bar_x + lw + 6, ry + 10.5, f"{lv:.2f} s", size=11, fill=t["val"], weight="700"))
            parts.append(f'  <rect x="{bar_x:.1f}" y="{ry+17:.1f}" width="{pw_bar:.1f}" height="13" rx="3" fill="{t["peer1"]}"/>')
            parts.append(text_el(bar_x + pw_bar + 6, ry + 27.5, f"{pv:.2f} s", size=11, fill=t["val_muted"]))
            ry += 56

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexdb_oltp_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 326
    parts = [
        text_el(22, 30, "LexDB vs PostgreSQL 18.6 — Durable OLTP Writes & 3-Replica Read Scaling", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Transactions/sec on 1M rows, 4 physical cores at fixed 3.8 GHz (fsync + synchronous commit on) — higher is better", size=11.5, fill=t["sub"]),
        draw_legend([("LexDB (group commit / 3 replicas)", t["lex"]), ("PostgreSQL 18.6 (4 cores)", t["peer1"])], 22, 70, t),
    ]

    panels = [
        (
            22, 84, 388, 222,
            "Durable Updates (pgbench, commits/s)",
            [
                ("1 client", 4.06, 1.50, "2.71×", 72.0),
                ("8 clients", 17.57, 6.54, "2.69×", 72.0),
                ("32 clients", 65.25, 23.41, "2.79×", 72.0),
            ],
            lambda v: f"{v:.1f}k/s",
        ),
        (
            430, 84, 388, 222,
            "Point Selects (1c & 3-Replica 32c, ops/s)",
            [
                ("pgbench 1c (1 proc)", 81.6, 64.3, "1.27×", 520.0),
                ("pgbench 32c (3 rep)", 470.8, 325.1, "1.45×", 520.0),
                ("sysbench 32c (3 rep)", 424.7, 334.1, "1.27×", 520.0),
            ],
            lambda v: f"{v:.1f}k/s",
        ),
    ]

    for px, py, pw, ph, ptitle, rows, fmt in panels:
        parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
        parts.append(text_el(px + 14, py + 22, ptitle, size=12.5, fill=t["title"], weight="600"))
        bar_x = px + 136
        bar_w = pw - 210
        ry = py + 44
        for label, lv, pv, badge, scale in rows:
            parts.append(text_el(bar_x - 10, ry + 13, label, size=11, fill=t["label"], weight="600", anchor="end"))
            parts.append(text_el(bar_x - 10, ry + 27, badge + " faster", size=10, fill=t["badge_fg"], weight="600", anchor="end"))
            lw = max(4.0, (lv / scale) * bar_w)
            pw_bar = max(4.0, (pv / scale) * bar_w)
            parts.append(f'  <rect x="{bar_x:.1f}" y="{ry:.1f}" width="{lw:.1f}" height="13" rx="3" fill="{t["lex"]}"/>')
            parts.append(text_el(bar_x + lw + 6, ry + 10.5, fmt(lv), size=11, fill=t["val"], weight="700"))
            parts.append(f'  <rect x="{bar_x:.1f}" y="{ry+17:.1f}" width="{pw_bar:.1f}" height="13" rx="3" fill="{t["peer1"]}"/>')
            parts.append(text_el(bar_x + pw_bar + 6, ry + 27.5, fmt(pv), size=11, fill=t["val_muted"]))
            ry += 56

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexdb_graph_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 310
    parts = [
        text_el(22, 30, "LexDB SQL:2023 Property Graphs (GRAPH_TABLE) vs Relational & Graph Engines", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Total suite wall time on 1 core / 1 thread at fixed 3.8 GHz (exact result parity) — lower is better", size=11.5, fill=t["sub"]),
    ]

    # Left panel: Social Graph 11q (ms)
    px, py, pw, ph = 22, 66, 388, 224
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "Social Graph 11q (1.1M edges, ms)", size=12.5, fill=t["title"], weight="600"))
    social = [
        ("LexDB (#1)", 451.2, t["lex"], "1.0×"),
        ("DuckDB + DuckPGQ", 962.2, t["peer2"], "2.13×"),
        ("Kùzu 0.11.3", 1367.4, t["peer3"], "3.03×"),
        ("PostgreSQL 18", 5660.5, t["peer1"], "12.5×"),
    ]
    bar_x = px + 130
    bar_w = pw - 216
    ry = py + 44
    for name, val, col, mult in social:
        bw = max(6.0, (val / 5800.0) * bar_w)
        is_lex = name.startswith("LexDB")
        parts.append(text_el(bar_x - 10, ry + 14, name, size=11.5, fill=t["label"], weight="700" if is_lex else "500", anchor="end"))
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry+2:.1f}" width="{bw:.1f}" height="16" rx="3.5" fill="{col}"/>')
        vtxt = f"{val:,.1f} ms" if is_lex else f"{val:,.0f} ms ({mult})"
        parts.append(text_el(bar_x + bw + 6, ry + 14, vtxt, size=10.5, fill=t["val"] if is_lex else t["val_muted"], weight="700" if is_lex else "400"))
        ry += 42

    # Right panel: LDBC LSQB SF1 (seconds)
    px, py, pw, ph = 430, 66, 388, 224
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "LDBC LSQB SF1 (22.2M edges, seconds)", size=12.5, fill=t["title"], weight="600"))
    lsqb = [
        ("DuckPGQ (+FK, mem)", 4.56, t["peer2"], "in-mem"),
        ("LexDB (#1 disk DB)", 7.13, t["lex"], "1.0×"),
        ("PG 18 (8/9, Q9 T/O)", 98.10, t["peer1"], "8/9"),
        ("Kùzu 0.11.3", 104.96, t["peer3"], "14.7×"),
        ("Neo4j 5.26 CE", 156.04, t["peer4"], "21.9×"),
    ]
    bar_x = px + 132
    bar_w = pw - 220
    ry = py + 40
    for name, val, col, note in lsqb:
        bw = max(6.0, (val / 162.0) * bar_w)
        is_lex = name.startswith("LexDB")
        parts.append(text_el(bar_x - 10, ry + 13, name, size=11, fill=t["label"], weight="700" if is_lex else "500", anchor="end"))
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry+2:.1f}" width="{bw:.1f}" height="14" rx="3" fill="{col}"/>')
        vtxt = f"{val:.2f} s" if is_lex else f"{val:.1f} s ({note})"
        parts.append(text_el(bar_x + bw + 6, ry + 13, vtxt, size=10.5, fill=t["val"] if is_lex else t["val_muted"], weight="700" if is_lex else "400"))
        ry += 35

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexdb_summary_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 458
    rows = [
        ("TPC-H SF1 (Disk-Cold, 22q)", 2.95, "13.53 s vs 39.86 s · parallel cold I/O", t["lex_cold"]),
        ("Durable OLTP Updates (32c)", 2.79, "65.2k/s vs 23.4k/s · 0.41 ms p50", t["lex"]),
        ("JSONBench 1M (Warm, 5q, 1 core)", 2.37, "0.84 s vs 1.98 s · 5/5 faster · cold 6.62×", t["lex"]),
        ("ClickBench 1M (Warm, 43q)", 2.31, "4.96 s vs 11.47 s · 42/43 faster (Cells)", t["lex"]),
        ("Bulk \\copy Load (10M rows)", 2.16, "3.53 s vs 7.64 s · 2.1 GB RSS", t["lex"]),
        ("TPC-H SF1 (Warm, 22q)", 1.98, "4.51 s vs 8.93 s · 1.95× less CPU (Cells)", t["lex"]),
        ("JSON Output (TPC-H, 10q, 1 core)", 1.96, "0.51× geomean · 9/10 level/ahead · bulk 4.1–5.0×", t["lex"]),
        ("OLTP Selects (32c, 3 replicas)", 1.45, "470–472k/s vs 325.1k/s · 0.18 ms lag", t["lex"]),
        ("ClickBench 1M (Disk-Cold, 43q)", 1.10, "19.83 s vs 21.83 s · parallel read-ahead", t["lex_cold"]),
    ]
    max_val = 3.5
    left = 205
    right = 605
    bar_span = right - left
    top = 84
    bottom = 390

    parts = [
        text_el(22, 30, "LexDB Speedup Relative to PostgreSQL 18.6", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Speedup multiple over 4-core PostgreSQL 18.6 (fixed 3.8 GHz, durable fsync on, no MVs) — higher is better", size=11.5, fill=t["sub"]),
        draw_legend([("LexDB Warm / OLTP / Load", t["lex"]), ("LexDB True Disk-Cold (drop_caches=3)", t["lex_cold"]), ("PostgreSQL 18.6 baseline (1.0×)", t["peer1"])], 22, 70, t),
    ]

    for tick in [0.0, 1.0, 2.0, 3.0]:
        tx = left + (tick / max_val) * bar_span
        is_base = tick == 1.0
        stroke = t["peer1"] if is_base else t["grid"]
        dash = ' stroke-dasharray="4,3"' if is_base else ""
        sw = "1.4" if is_base else "1"
        parts.append(f'  <line x1="{tx:.1f}" y1="{top-4}" x2="{tx:.1f}" y2="{bottom}" stroke="{stroke}" stroke-width="{sw}"{dash}/>')
        lbl = "1.0× (PG 18)" if is_base else f"{tick:.0f}×"
        parts.append(text_el(tx, bottom + 15, lbl, size=10.5, fill=t["label"] if is_base else t["sub"], weight="600" if is_base else "400", anchor="middle"))

    y = top + 6
    for label, mult, detail, col in rows:
        bw = (mult / max_val) * bar_span
        parts.append(text_el(left - 12, y + 13, label, size=11.5, fill=t["label"], weight="600", anchor="end"))
        parts.append(f'  <rect x="{left:.1f}" y="{y:.1f}" width="{bw:.1f}" height="18" rx="3.5" fill="{col}"/>')
        parts.append(text_el(left + bw + 7, y + 13, f"{mult:.2f}×", size=11.5, fill=t["val"], weight="700"))
        parts.append(text_el(w - 20, y + 13, detail, size=10.5, fill=t["val_muted"], anchor="end"))
        y += 33

    # Property graph highlight footer banner
    by = 414
    parts.append(f'  <rect x="22" y="{by}" width="{w-44}" height="28" rx="6" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(34, by + 18, "Property Graphs (1 core):", size=11, fill=t["badge_fg"], weight="700"))
    parts.append(text_el(174, by + 18, "Social 11q: 12.5× PG 18 (451 ms, #1 vs DuckPGQ & Kùzu) · LDBC LSQB SF1: 7.13 s (#1 disk-backed DB, 14.7× Kùzu)", size=11, fill=t["label"], weight="500"))

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexdb_mv_skip_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 354
    parts = [
        text_el(22, 30, "Incremental Materialized Views & Transparent Query Rewrite (1M Rows)", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Fixed 3.8 GHz (4 cores) — lower is better · Unmodified base-table queries transparently rewritten and updated in O(Δ)", size=11.5, fill=t["sub"]),
        draw_legend([("LexDB FAST Update", t["lex"]), ("LexDB MV Query Rewrite", t["lex_cold"]), ("PG 18 REFRESH (4p) / Base Query", t["peer1"])], 22, 70, t),
    ]

    # Left panel: Incremental FAST update vs PG 18 4-proc REFRESH (ms, shared scale)
    px, py, pw, ph = 22, 84, 388, 250
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "1-Row Live Update: LexDB FAST vs PG REFRESH", size=12, fill=t["title"], weight="600"))
    left_rows = [
        ("Grouped MV", 0.83, 60.6, "73× faster"),
        ("3-Level DAG", 0.50, 152.7, "305× faster"),
        ("4 Analytic MVs", 4.53, 236.3, "52× faster"),
        ("HLL++ / t-digest", 0.47, 415.6, "884× faster"),
    ]
    bar_x = px + 118
    bar_w = pw - 196
    ry = py + 42
    for label, lv, pv, badge in left_rows:
        parts.append(text_el(bar_x - 10, ry + 12, label, size=11, fill=t["label"], weight="600", anchor="end"))
        parts.append(text_el(bar_x - 10, ry + 25, badge, size=10, fill=t["badge_fg"], weight="600", anchor="end"))
        lw = max(4.0, (lv / 435.0) * bar_w)
        pw_bar = max(4.0, (pv / 435.0) * bar_w)
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry:.1f}" width="{lw:.1f}" height="12" rx="3" fill="{t["lex"]}"/>')
        parts.append(text_el(bar_x + lw + 6, ry + 10, f"{lv:.2f} ms", size=10.5, fill=t["val"], weight="700"))
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry+16:.1f}" width="{pw_bar:.1f}" height="12" rx="3" fill="{t["peer1"]}"/>')
        parts.append(text_el(bar_x + pw_bar + 6, ry + 26, f"{pv:.1f} ms", size=10.5, fill=t["val_muted"]))
        ry += 50

    # Right panel: Query latency Before vs After (per-row normalized to baseline = 100%)
    px, py, pw, ph = 430, 84, 388, 250
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "Query Latency: Baseline Scan vs MV Rewrite", size=12, fill=t["title"], weight="600"))
    right_rows = [
        ("Sketch MV rewrite", 0.52, 219.5, "422× faster", t["lex_cold"]),
        ("Grouped MV rewrite", 0.21, 8.74, "42× faster", t["lex_cold"]),
        ("CB q27 (counter MV)", 0.52, 131.1, "252× faster", t["lex"]),
        ("CB q8 (region MV)", 2.92, 70.8, "24× faster", t["lex"]),
    ]
    bar_x = px + 132
    bar_w = pw - 210
    ry = py + 42
    for label, av, bv, badge, col in right_rows:
        parts.append(text_el(bar_x - 10, ry + 12, label, size=11, fill=t["label"], weight="600", anchor="end"))
        parts.append(text_el(bar_x - 10, ry + 25, badge, size=10, fill=t["badge_fg"], weight="600", anchor="end"))
        aw = max(4.0, (av / bv) * bar_w)
        bw = bar_w
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry:.1f}" width="{aw:.1f}" height="12" rx="3" fill="{col}"/>')
        parts.append(text_el(bar_x + aw + 6, ry + 10, f"{av:.2f} ms", size=10.5, fill=t["val"], weight="700"))
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry+16:.1f}" width="{bw:.1f}" height="12" rx="3" fill="{t["peer1"]}"/>')
        bfmt = f"{bv:.1f} ms" if bv >= 10 else f"{bv:.2f} ms"
        parts.append(text_el(bar_x + bw + 6, ry + 26, bfmt, size=10.5, fill=t["val_muted"]))
        ry += 50

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexdb_compression_chart(theme_name: str) -> str:
    """Disk size of TPC-H SF1 lineitem (6,001,215 rows, one COPY), measured 2026-11-30 (design/lexdb.md 9.152, 9.153).
    PostgreSQL 18.6: pg_relation_size of the heap (922,419,200) and lineitem_pkey (134,897,664); LexDB: its data file
    after the load's checkpoint (the table is its primary key's tree). Sizes do not depend on the clock."""
    t = THEMES[theme_name]
    w, h = 840, 262
    parts = [
        text_el(22, 30, "Compressed Tables: TPC-H lineitem on Disk (6M Rows)", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Smaller is better · Table plus primary key, after the same COPY · Every query and update works unchanged", size=11.5, fill=t["sub"]),
    ]
    px, py, pw, ph = 22, 64, 796, 182
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    rows = [
        ("PostgreSQL 18.6", "heap + primary key", 1057, t["peer1"], ""),
        ("LexDB", "column leaves", 346, t["lex"], "3.1× smaller"),
        ("LexDB compressed", "USING compressed (zstd)", 207, t["lex_cold"], "5.1× smaller"),
        ("LexDB compressed", "+ the table's dictionary", 175, t["lex_cold"], "6.0× smaller"),
    ]
    bar_x = px + 210
    bar_w = pw - 330
    ry = py + 22
    for label, sub, mb, col, badge in rows:
        parts.append(text_el(bar_x - 12, ry + 12, label, size=12, fill=t["label"], weight="600", anchor="end"))
        parts.append(text_el(bar_x - 12, ry + 26, sub, size=10, fill=t["val_muted"], anchor="end"))
        bw = max(4.0, mb / 1057.0 * bar_w)
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry + 4:.1f}" width="{bw:.1f}" height="18" rx="3" fill="{col}"/>')
        parts.append(text_el(bar_x + bw + 8, ry + 17, f"{mb:,} MB", size=11.5, fill=t["val"], weight="700"))
        if badge:
            parts.append(text_el(bar_x + bw + 82, ry + 17, badge, size=11, fill=t["badge_fg"], weight="600"))
        ry += 40
    return svg_wrap(w, h, "\n".join(parts), t)


def make_lxa_summary_chart(theme_name: str) -> str:
    """lxa against OpenCode 2.4.4 (LXA.md). Disk (2026-12-10): lxa's -Os executable (5,257,384 bytes; 4.90 MB stripped;
    TLS 1.3 and crypto are pure Lexell, while it links the system's libc, libm, SQLite and zstd, not counted) against
    OpenCode's executable (266,795,184 bytes, opencode.exe) and its whole install (532,380,655 bytes, du -sb). Memory
    (2026-12-08): lxa's resident memory (VmRSS) from lexell/cmd/lxa_soak.py, at start, the peak of a live DeepSeek V4.1
    Flash session (10 prompts, 5 subagents at once), and the peak with 20 scripted subagents at once each making 60 tool
    calls; OpenCode's two processes (TUI and serve) idle a minute after start in an empty project with no prompt, PSS
    (476 MB RSS)."""
    t = THEMES[theme_name]
    w, h = 840, 470
    parts = [
        text_el(22, 30, "lxa vs. OpenCode: Size on Disk and Memory While Running", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Smaller is better · lxa is one native executable written in Lexell · Disk 2026-12-10, memory 2026-12-08", size=11.5, fill=t["sub"]),
    ]

    def panel(py, ph, title, rows, scale, unit_fmt):
        parts.append(f'  <rect x="22" y="{py}" width="796" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
        parts.append(text_el(36, py + 22, title, size=12.5, fill=t["title"], weight="700"))
        bar_x = 22 + 250
        bar_w = 796 - 250 - 150
        ry = py + 34
        for label, sub, val, col, badge in rows:
            parts.append(text_el(bar_x - 12, ry + 12, label, size=12, fill=t["label"], weight="600", anchor="end"))
            parts.append(text_el(bar_x - 12, ry + 26, sub, size=10, fill=t["val_muted"], anchor="end"))
            bw = max(3.0, val / scale * bar_w)
            parts.append(f'  <rect x="{bar_x:.1f}" y="{ry + 4:.1f}" width="{bw:.1f}" height="18" rx="3" fill="{col}"/>')
            vs = unit_fmt(val)
            parts.append(text_el(bar_x + bw + 8, ry + 17, vs, size=11.5, fill=t["val"], weight="700"))
            if badge:
                parts.append(text_el(bar_x + bw + 16 + len(vs) * 7, ry + 17, badge, size=11, fill=t["badge_fg"], weight="600"))
            ry += 38

    disk = [
        ("lxa", "the executable (-Os)", 5.3, t["lex"], "51× smaller than OpenCode's"),
        ("OpenCode 2.4.4", "the executable", 266.8, t["peer1"], ""),
        ("OpenCode 2.4.4", "the whole install", 532.4, t["peer1"], ""),
    ]
    panel(64, 156, "On disk", disk, 532.4, lambda v: f"{v:.1f} MB")
    mem = [
        ("lxa", "at start", 9.8, t["lex"], ""),
        ("lxa", "a real DeepSeek session, peak", 23.4, t["lex"], "18× less than OpenCode idle"),
        ("lxa", "20 subagents at once, peak", 95.6, t["lex_cold"], ""),
        ("OpenCode 2.4.4", "idle, no prompt yet", 410.0, t["peer1"], ""),
    ]
    panel(232, 194, "Memory while running", mem, 532.4, lambda v: f"{v:.1f} MB")
    parts.append(text_el(22, 450, "lxa: resident memory (RSS) of one process. OpenCode: PSS of its two processes (476 MB RSS). "
                         "lxa links only libc, libm, SQLite and zstd (TLS is built in).", size=10, fill=t["val_muted"]))
    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexdb_match_recognize_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 316
    parts = [
        text_el(22, 30, "SQL:2016 MATCH_RECOGNIZE — Row Pattern Matching in One Query", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Declarative regex matching over ordered rows across PostgreSQL, SQL Server, and Oracle doors", size=11.5, fill=t["sub"]),
    ]

    # Left panel: V-shaped price reversal PATTERN (strt down+ up+)
    px, py, pw, ph = 22, 64, 428, 232
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "V-Shaped Reversal:  PATTERN (strt down+ up+)", size=12, fill=t["title"], weight="600"))

    # Time series points: (x_idx, price, role)
    pts = [
        (0, 102, "none"),
        (1, 104, "strt"),
        (2, 97, "down"),
        (3, 89, "down"),
        (4, 83, "down"),
        (5, 91, "up"),
        (6, 99, "up"),
        (7, 105, "up"),
        (8, 103, "none"),
        (9, 104, "none"),
    ]
    gx0, gx1 = px + 46, px + pw - 22
    gy0, gy1 = py + 56, py + ph - 42

    def map_x(i):
        return gx0 + (i / 9.0) * (gx1 - gx0)

    def map_y(v):
        return gy1 - ((v - 78.0) / 34.0) * (gy1 - gy0)

    # Grid lines
    for pv in [80, 90, 100, 110]:
        yy = map_y(pv)
        parts.append(f'  <line x1="{gx0:.1f}" y1="{yy:.1f}" x2="{gx1:.1f}" y2="{yy:.1f}" stroke="{t["grid"]}" stroke-width="1"/>')
        parts.append(text_el(gx0 - 8, yy + 3.5, f"${pv}", size=9.5, fill=t["sub"], anchor="end"))

    # Highlighted match region (indices 1..7)
    mx0 = map_x(1) - 12
    mx1 = map_x(7) + 12
    parts.append(f'  <rect x="{mx0:.1f}" y="{gy0-18:.1f}" width="{mx1-mx0:.1f}" height="{gy1-gy0+22:.1f}" rx="6" fill="{t["badge_bg"]}" opacity="0.55"/>')
    parts.append(text_el((mx0 + mx1) / 2, gy0 - 5, "Matched V-Reversal ($83 bottom → $105 rebound)", size=10, fill=t["badge_fg"], weight="700", anchor="middle"))

    # Polyline segments colored by direction
    for idx in range(len(pts) - 1):
        i0, v0, r0 = pts[idx]
        i1, v1, r1 = pts[idx + 1]
        seg_col = t["peer4"] if r1 == "down" else (t["lex_cold"] if r1 == "up" else t["peer1"])
        sw = "2.6" if r1 in ("down", "up") else "1.6"
        parts.append(f'  <line x1="{map_x(i0):.1f}" y1="{map_y(v0):.1f}" x2="{map_x(i1):.1f}" y2="{map_y(v1):.1f}" stroke="{seg_col}" stroke-width="{sw}" stroke-linecap="round"/>')

    # Dots + annotations
    role_col = {"none": t["peer1"], "strt": t["lex"], "down": t["peer4"], "up": t["lex_cold"]}
    for i, v, role in pts:
        cx, cy = map_x(i), map_y(v)
        r = "4.8" if role != "none" else "3.3"
        parts.append(f'  <circle cx="{cx:.1f}" cy="{cy:.1f}" r="{r}" fill="{role_col[role]}" stroke="{t["panel"]}" stroke-width="1.5"/>')
        parts.append(text_el(cx, gy1 + 14, f"t{i+1}", size=9.5, fill=t["sub"], anchor="middle"))
    parts.append(text_el(map_x(1), map_y(104) - 9, "strt", size=9.5, fill=t["lex"], weight="700", anchor="middle"))
    parts.append(text_el(map_x(4), map_y(83) + 14, "down+", size=9.5, fill=t["peer4"], weight="700", anchor="middle"))
    parts.append(text_el(map_x(7), map_y(105) - 9, "up+", size=9.5, fill=t["lex_cold"], weight="700", anchor="middle"))

    # Mini legend at bottom of left panel
    parts.append(draw_legend([("strt", t["lex"]), ("down+", t["peer4"]), ("up+", t["lex_cold"]), ("unmatched", t["peer1"])], px + 16, py + ph - 9, t))

    # Right panel: Sessionization / Gaps & Islands PATTERN (strt cont*)
    px, py, pw, ph = 468, 64, 350, 232
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "Sessionization:  PATTERN (strt cont*)", size=12, fill=t["title"], weight="600"))
    parts.append(text_el(px + 14, py + 38, "DEFINE cont AS ts - prev(ts) <= 10", size=10.5, fill=t["sub"]))

    tx0, tx1 = px + 24, px + pw - 24
    ty = py + 128

    def map_t(ts):
        return tx0 + ((ts - 4.0) / 55.0) * (tx1 - tx0)

    # Session highlight boxes (generous padding so titles fit comfortably inside)
    s1x0, s1x1 = map_t(10) - 18, map_t(20) + 18
    s2_mid = (map_t(45) + map_t(50)) / 2
    s2_hw = max((map_t(50) - map_t(45)) / 2 + 24, 52.0)
    s2x0, s2x1 = s2_mid - s2_hw, s2_mid + s2_hw
    parts.append(f'  <rect x="{s1x0:.1f}" y="{ty-46:.1f}" width="{s1x1-s1x0:.1f}" height="76" rx="7" fill="{t["badge_bg"]}" stroke="{t["lex"]}" stroke-width="1.3"/>')
    parts.append(text_el((s1x0 + s1x1) / 2, ty - 29, "Session 1 (n=3)", size=10.5, fill=t["badge_fg"], weight="700", anchor="middle"))
    parts.append(f'  <rect x="{s2x0:.1f}" y="{ty-46:.1f}" width="{s2x1-s2x0:.1f}" height="76" rx="7" fill="{t["badge_bg"]}" stroke="{t["peer3"]}" stroke-width="1.3"/>')
    parts.append(text_el((s2x0 + s2x1) / 2, ty - 29, "Session 2 (n=2)", size=10.5, fill=t["peer3"], weight="700", anchor="middle"))

    # Timeline axis
    parts.append(f'  <line x1="{tx0:.1f}" y1="{ty:.1f}" x2="{tx1:.1f}" y2="{ty:.1f}" stroke="{t["border"]}" stroke-width="2"/>')
    # Gap callout between Session 1 box and Session 2 box
    gx_mid = (s1x1 + s2x0) / 2
    parts.append(f'  <line x1="{s1x1+4:.1f}" y1="{ty-12:.1f}" x2="{s2x0-4:.1f}" y2="{ty-12:.1f}" stroke="{t["peer4"]}" stroke-width="1.4" stroke-dasharray="3,2"/>')
    parts.append(text_el(gx_mid, ty - 18, "gap 25 (> 10)", size=10, fill=t["peer4"], weight="700", anchor="middle"))

    # Event nodes
    events = [(10, "strt", t["lex"]), (14, "cont", t["lex_cold"]), (20, "cont", t["lex_cold"]), (45, "strt", t["peer3"]), (50, "cont", t["lex_cold"])]
    for ts, role, col in events:
        ex = map_t(ts)
        parts.append(f'  <circle cx="{ex:.1f}" cy="{ty:.1f}" r="5.5" fill="{col}" stroke="{t["panel"]}" stroke-width="1.5"/>')
        parts.append(text_el(ex, ty + 18, str(ts), size=10, fill=t["label"], weight="600", anchor="middle"))
        parts.append(text_el(ex, ty - 10, role, size=9, fill=col, weight="700", anchor="middle"))

    # Output rows summary at bottom of right panel
    parts.append(text_el(px + 14, py + ph - 34, "Returned summary rows (ONE ROW PER MATCH):", size=10, fill=t["sub"], weight="600"))
    parts.append(text_el(px + 14, py + ph - 16, "sid=1: n=3, t0=10, t1=20   ·   sid=2: n=2, t0=45, t1=50", size=10.5, fill=t["label"], weight="600"))

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexell_micro_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 560
    # All 19 shared normal scalar benchmarks (Lexell / Rust ratio, <1.0 = Lexell faster)
    rows = [
        ("alloc", 22, 427),
        ("lists", 95, 592),
        ("trees", 85, 415),
        ("strings", 94, 340),
        ("matmul", 47, 133),
        ("maps", 315, 794),
        ("interp", 166, 288),
        ("bitpack", 277, 463),
        ("fib", 701, 1061),
        ("sieve", 381, 572),
        ("array", 325, 438),
        ("enum_eval", 156, 172),
        ("hashagg", 155, 167),
        ("varint_csv", 96, 101),
        ("closures", 81, 82),
        ("btree", 130, 131),
        ("loop", 533, 534),
        ("tokens", 144, 134),
        ("nbody", 234, 208),
    ]
    max_ratio = 1.25
    left = 108
    right = 620
    bar_span = right - left
    top = 82
    bottom = 492

    parts = [
        text_el(22, 30, "Scalar Microbenchmarks — Lexell vs Rust (Relative Wall Time)", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Ratio = Lexell / Rust at fixed 3.8 GHz (native -O vs rustc opt-level=3) — lower is better (below 1.0× favors Lexell)", size=11.5, fill=t["sub"]),
        draw_legend([("Lexell faster or level (<= 1.00×)", t["lex"]), ("Rust faster (> 1.00×)", t["peer1"]), ("Rust baseline (1.0×)", t["peer2"])], 22, 70, t),
    ]

    for tick in [0.0, 0.5, 1.0]:
        tx = left + (tick / max_ratio) * bar_span
        is_base = tick == 1.0
        stroke = t["peer2"] if is_base else t["grid"]
        dash = ' stroke-dasharray="4,3"' if is_base else ""
        sw = "1.5" if is_base else "1"
        parts.append(f'  <line x1="{tx:.1f}" y1="{top-4}" x2="{tx:.1f}" y2="{bottom}" stroke="{stroke}" stroke-width="{sw}"{dash}/>')
        lbl = "1.0× (Rust)" if is_base else f"{tick:.1f}×"
        parts.append(text_el(tx, bottom + 15, lbl, size=10.5, fill=t["label"] if is_base else t["sub"], weight="600" if is_base else "400", anchor="middle"))

    y = top + 2
    for name, lv, rv in rows:
        ratio = lv / rv
        bw = max(4.0, (ratio / max_ratio) * bar_span)
        col = t["lex"] if ratio <= 1.005 else t["peer1"]
        parts.append(text_el(left - 10, y + 12, name, size=11, fill=t["label"], weight="600", anchor="end"))
        parts.append(f'  <rect x="{left:.1f}" y="{y+1:.1f}" width="{bw:.1f}" height="14" rx="3" fill="{col}"/>')
        parts.append(text_el(left + bw + 6, y + 12, f"{ratio:.2f}×", size=10.5, fill=t["val"] if ratio <= 1.005 else t["val_muted"], weight="700" if ratio <= 1.005 else "400"))
        parts.append(text_el(w - 20, y + 12, f"{lv:,} ms vs {rv:,} ms", size=10, fill=t["val_muted"], anchor="end"))
        y += 21.4

    by = 516
    parts.append(f'  <rect x="22" y="{by}" width="{w-44}" height="28" rx="6" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(34, by + 18, "Summary:", size=11, fill=t["badge_fg"], weight="700"))
    parts.append(text_el(98, by + 18, "17/19 faster than Rust (max 1.12×) · 15/20 faster than warm Java · pingpong 1.78× Go (243 vs 432 ms)", size=10.6, fill=t["label"], weight="500"))
    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexell_micro_java_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 580
    # All 20 normal scalar benchmarks (Lexell / Java 21 warm C2 JIT ratio, <1.0 = Lexell faster)
    rows = [
        ("pingpong", 243, 3035),
        ("bitpack", 277, 752),
        ("closures", 81, 217),
        ("interp", 166, 430),
        ("sieve", 381, 671),
        ("alloc", 22, 36),
        ("tokens", 144, 231),
        ("varint_csv", 96, 132),
        ("nbody", 234, 317),
        ("loop", 533, 677),
        ("hashagg", 155, 186),
        ("maps", 315, 368),
        ("fib", 701, 793),
        ("array", 325, 356),
        ("btree", 130, 136),
        ("enum_eval", 156, 142),
        ("matmul", 47, 41),
        ("lists", 95, 73),
        ("strings", 94, 57),
        ("trees", 85, 49),
    ]
    max_ratio = 2.0
    left = 108
    right = 620
    bar_span = right - left
    top = 82
    bottom = 514

    parts = [
        text_el(22, 30, "Scalar Microbenchmarks — Lexell vs Java 21 Warm JIT (Relative Wall Time)", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Ratio = Lexell / Java 21 (warm C2 JIT) at fixed 3.8 GHz — lower is better (below 1.0× favors Lexell)", size=11.5, fill=t["sub"]),
        draw_legend([("Lexell faster or level (<= 1.00×)", t["lex"]), ("Java 21 C2 JIT faster (> 1.00×)", t["peer1"]), ("Java baseline (1.0×)", t["peer2"])], 22, 70, t),
    ]

    for tick in [0.0, 0.5, 1.0, 1.5, 2.0]:
        tx = left + (tick / max_ratio) * bar_span
        is_base = tick == 1.0
        stroke = t["peer2"] if is_base else t["grid"]
        dash = ' stroke-dasharray="4,3"' if is_base else ""
        sw = "1.5" if is_base else "1"
        parts.append(f'  <line x1="{tx:.1f}" y1="{top-4}" x2="{tx:.1f}" y2="{bottom}" stroke="{stroke}" stroke-width="{sw}"{dash}/>')
        lbl = "1.0× (Java)" if is_base else f"{tick:.1f}×"
        parts.append(text_el(tx, bottom + 15, lbl, size=10.5, fill=t["label"] if is_base else t["sub"], weight="600" if is_base else "400", anchor="middle"))

    y = top + 2
    for name, lv, jv in rows:
        ratio = lv / jv
        bw = max(4.0, (ratio / max_ratio) * bar_span)
        col = t["lex"] if ratio <= 1.005 else t["peer1"]
        parts.append(text_el(left - 10, y + 12, name, size=11, fill=t["label"], weight="600", anchor="end"))
        parts.append(f'  <rect x="{left:.1f}" y="{y+1:.1f}" width="{bw:.1f}" height="14" rx="3" fill="{col}"/>')
        parts.append(text_el(left + bw + 6, y + 12, f"{ratio:.2f}×", size=10.5, fill=t["val"] if ratio <= 1.005 else t["val_muted"], weight="700" if ratio <= 1.005 else "400"))
        parts.append(text_el(w - 20, y + 12, f"{lv:,} ms vs {jv:,} ms", size=10, fill=t["val_muted"], anchor="end"))
        y += 21.4

    by = 538
    parts.append(f'  <rect x="22" y="{by}" width="{w-44}" height="28" rx="6" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(34, by + 18, "Summary:", size=11, fill=t["badge_fg"], weight="700"))
    parts.append(text_el(98, by + 18, "15/20 faster than warm Java (pingpong 12.5×, bitpack/closures 2.7×, interp 2.6×) · 2–156 MB RSS vs JVM 43–2,325 MB", size=10.6, fill=t["label"], weight="500"))
    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexell_simd_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 360
    groups = [
        ("array_vec", 89, 91, 102, "3.65× vs scalar · 0.88× Java"),
        ("sieve_vec", 307, 318, 380, "0.97× Rust · 0.81× Java"),
        ("matmul_vec", 52, 44, 49, "1.07× Java · 1.18× Rust"),
        ("bitpack_vec", 212, 211, 378, "1.31× vs scalar · 0.56× Java"),
        ("dot_vec", 46, 45, 43, "1.02× Rust · 1.07× Java"),
    ]
    max_val = 420.0
    left = 112
    right = 640
    bar_span = right - left
    top = 86
    bottom = 326

    parts = [
        text_el(22, 30, "Explicit 256-bit AVX2 SIMD — Safe vector[T] vs Rust unsafe & Java Vector API", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Wall time in milliseconds at fixed 3.8 GHz — lower is better · Lexell RSS 3–31 MB vs JVM 100–686 MB", size=11.5, fill=t["sub"]),
        draw_legend([("Lexell vector[T] (safe)", t["lex"]), ("Rust std::arch AVX2 (unsafe)", t["peer1"]), ("Java 21 Vector API (warm)", t["peer2"])], 22, 70, t),
    ]

    for tick in [0, 100, 200, 300, 400]:
        tx = left + (tick / max_val) * bar_span
        parts.append(f'  <line x1="{tx:.1f}" y1="{top-4}" x2="{tx:.1f}" y2="{bottom}" stroke="{t["grid"]}" stroke-width="1"/>')
        parts.append(text_el(tx, bottom + 15, f"{tick} ms", size=10.5, fill=t["sub"], anchor="middle"))

    y = top + 4
    for name, lv, rv, jv, note in groups:
        bh = 10
        gap = 3
        gh = 3 * bh + 2 * gap
        parts.append(text_el(left - 12, y + gh / 2 + 4, name, size=11.5, fill=t["label"], weight="600", anchor="end"))
        for idx, (val, col) in enumerate([(lv, t["lex"]), (rv, t["peer1"]), (jv, t["peer2"])]):
            by = y + idx * (bh + gap)
            bw = max(4.0, (val / max_val) * bar_span)
            parts.append(f'  <rect x="{left:.1f}" y="{by:.1f}" width="{bw:.1f}" height="{bh}" rx="2.5" fill="{col}"/>')
            parts.append(text_el(left + bw + 6, by + bh - 1, f"{val} ms", size=10, fill=t["val"] if idx == 0 else t["val_muted"], weight="700" if idx == 0 else "400"))
        parts.append(text_el(w - 20, y + gh / 2 + 4, note, size=10.5, fill=t["badge_fg"], weight="600", anchor="end"))
        y += gh + 12
        if name != groups[-1][0]:
            parts.append(f'  <line x1="20" y1="{y-6:.1f}" x2="{w-20}" y2="{y-6:.1f}" stroke="{t["grid"]}" stroke-width="1" stroke-dasharray="3,3"/>')

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexell_regex_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 344
    # Relative wall time Lexell vs Rust regex + Go speedup callouts (3.2 MB corpus)
    rows = [
        ("\\w+", 1.93, 20.21, 161.6),
        ("(?m)^ERROR .*timeout$", 0.19, 0.74, 38.1),
        ("(?i)sherlock", 0.30, 0.55, 90.8),
        ("alternation (4 words)", 0.39, 0.52, 162.1),
        ("email", 0.11, 0.12, 94.7),
        ("ISO dates (captures)", 1.99, 1.61, 86.7),
        ("Sherlock Holmes", 0.12, 0.09, 0.56),
    ]
    max_ratio = 1.9
    left = 165
    right = 560
    bar_span = right - left
    top = 84
    bottom = 308

    parts = [
        text_el(22, 30, "Regex Engine — Lexell vs Rust regex & Go regexp (3.2 MB Corpus)", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Ratio = Lexell / Rust regex (fixed 3.8 GHz) — lower is better · Lexell is 4.7×–861× faster than Go regexp on every pattern", size=11.5, fill=t["sub"]),
        draw_legend([("Lexell faster / level vs Rust", t["lex"]), ("Rust regex faster (50.5k + 20.8k LOC vs Lexell 6.5k LOC)", t["peer1"]), ("Rust baseline (1.0×)", t["peer2"])], 22, 70, t),
    ]

    for tick in [0.0, 0.5, 1.0, 1.5]:
        tx = left + (tick / max_ratio) * bar_span
        is_base = tick == 1.0
        stroke = t["peer2"] if is_base else t["grid"]
        dash = ' stroke-dasharray="4,3"' if is_base else ""
        sw = "1.5" if is_base else "1"
        parts.append(f'  <line x1="{tx:.1f}" y1="{top-4}" x2="{tx:.1f}" y2="{bottom}" stroke="{stroke}" stroke-width="{sw}"{dash}/>')
        lbl = "1.0× (Rust)" if is_base else f"{tick:.1f}×"
        parts.append(text_el(tx, bottom + 15, lbl, size=10.5, fill=t["label"] if is_base else t["sub"], weight="600" if is_base else "400", anchor="middle"))

    y = top + 6
    for name, lv, rv, gv in rows:
        ratio = lv / rv
        go_mult = gv / lv
        bw = max(6.0, (ratio / max_ratio) * bar_span)
        col = t["lex"] if ratio <= 1.0 else t["peer1"]
        parts.append(text_el(left - 10, y + 12, name, size=11, fill=t["label"], weight="600", anchor="end"))
        parts.append(f'  <rect x="{left:.1f}" y="{y:.1f}" width="{bw:.1f}" height="16" rx="3" fill="{col}"/>')
        parts.append(text_el(left + bw + 6, y + 12, f"{ratio:.2f}×", size=10.5, fill=t["val"] if ratio <= 1.0 else t["val_muted"], weight="700" if ratio <= 1.0 else "500"))
        go_s = f"{go_mult:.0f}×" if go_mult >= 10 else f"{go_mult:.1f}×"
        parts.append(text_el(w - 20, y + 12, f"{lv:g} vs {rv:g} ms Rust · {go_s} faster than Go", size=10, fill=t["badge_fg"] if ratio <= 1.0 else t["val_muted"], weight="600" if ratio <= 1.0 else "400", anchor="end"))
        y += 31

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexell_json_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 412
    parts = [
        text_el(22, 30, "JSON Library & jq Port — Lexell vs Rust, Node.js & jq 1.7.1 (80.2 MB)", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Wall time in milliseconds at fixed 3.8 GHz (best of 5; jq best of 3, identical SHA-256) — lower is better", size=11.5, fill=t["sub"]),
        draw_legend([
            ("Lexell (-O)", t["lex"]),
            ("Rust serde_json", t["peer1"]),
            ("Rust simd-json", t["peer3"]),
            ("Rust sonic-rs", t["lex_cold"]),
            ("Node.js v26", t["peer2"]),
        ], 22, 70, t),
    ]

    # Left panel: DOM Library vs Rust crates & Node.js
    px, py, pw, ph = 22, 84, 424, 308
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "Dynamic DOM vs Rust & Node.js (ms, lower is better)", size=12, fill=t["title"], weight="600"))
    dom_groups = [
        ("parse", "1.09× vs serde_json", [
            (217.7, t["lex"], True),
            (237.5, t["peer1"], False),
            (327.0, t["peer3"], False),
            (61.2, t["lex_cold"], False),
            (460.0, t["peer2"], False),
        ]),
        ("compact", "1.74× vs Node.js", [
            (180.9, t["lex"], True),
            (156.0, t["peer1"], False),
            (167.6, t["peer3"], False),
            (112.9, t["lex_cold"], False),
            (315.3, t["peer2"], False),
        ]),
        ("pretty", "2.82× vs Node.js", [
            (240.8, t["lex"], True),
            (212.1, t["peer1"], False),
            (179.1, t["peer3"], False),
            (165.8, t["lex_cold"], False),
            (679.5, t["peer2"], False),
        ]),
    ]
    bar_x = px + 114
    bar_w = pw - 186
    ry = py + 40
    for label, note, bars in dom_groups:
        scale = max(v for v, _, _ in bars)
        parts.append(text_el(bar_x - 8, ry + 26, label, size=11, fill=t["label"], weight="700", anchor="end"))
        parts.append(text_el(bar_x - 8, ry + 40, note, size=9.5, fill=t["badge_fg"], weight="600", anchor="end"))
        for k, (val, col, bold) in enumerate(bars):
            bw = max(4.0, (val / scale) * bar_w)
            y = ry + k * 15
            parts.append(f'  <rect x="{bar_x:.1f}" y="{y:.1f}" width="{bw:.1f}" height="11.5" rx="2.5" fill="{col}"/>')
            parts.append(text_el(bar_x + bw + 5, y + 9.5, f"{val:.1f} ms", size=9.5, fill=t["val"] if bold else t["val_muted"], weight="700" if bold else "400"))
        ry += 88

    # Right panel: jq filters vs jq 1.7.1
    px, py, pw, ph = 462, 84, 356, 308
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "Lexell jq vs jq 1.7.1 (ms, lower is better)", size=12, fill=t["title"], weight="600"))
    jq_rows = [
        ("jq .", 800, 2950, "3.7×"),
        ("jq -c .", 720, 2590, "3.6×"),
        ("jq length", 420, 1340, "3.2×"),
        ("qty | add", 570, 1630, "2.9×"),
        ("map(select)", 590, 1610, "2.7×"),
        ("group_by", 650, 1880, "2.9×"),
    ]
    bar_x = px + 92
    bar_w = pw - 166
    ry = py + 42
    for label, lv, rv, mult in jq_rows:
        parts.append(text_el(bar_x - 8, ry + 11, label, size=10.5, fill=t["label"], weight="600", anchor="end"))
        parts.append(text_el(bar_x - 8, ry + 23, mult + " faster", size=9.5, fill=t["badge_fg"], weight="600", anchor="end"))
        lw = max(4.0, (lv / 3000.0) * bar_w)
        rw = max(4.0, (rv / 3000.0) * bar_w)
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry:.1f}" width="{lw:.1f}" height="10.5" rx="2.5" fill="{t["lex"]}"/>')
        parts.append(text_el(bar_x + lw + 5, ry + 9, f"{lv:,} ms", size=10, fill=t["val"], weight="700"))
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry+14:.1f}" width="{rw:.1f}" height="10.5" rx="2.5" fill="{t["peer1"]}"/>')
        parts.append(text_el(bar_x + rw + 5, ry + 23, f"{rv:,} ms", size=10, fill=t["val_muted"]))
        ry += 43

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexell_decimal_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 378
    parts = [
        text_el(22, 30, "38-Digit Decimal — Lexell vs .NET System.Decimal & Java BigDecimal", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Nanoseconds per operation at fixed 3.8 GHz (CPU 2) — lower is better", size=11.5, fill=t["sub"]),
        draw_legend([("Lexell Decimal", t["lex"]), (".NET 10 System.Decimal", t["peer3"]), ("Java 21 BigDecimal", t["peer2"])], 22, 70, t),
    ]

    # Left panel: 19-digit ops (3 languages)
    px, py, pw, ph = 22, 84, 412, 274
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "19-Digit Operations (ns/op, lower is better)", size=12, fill=t["title"], weight="600"))
    d19 = [
        ("add (19d)", 9.4, 14.2, 16.5),
        ("mul (6×6)", 11.0, 14.4, 12.3),
        ("div (12/6)", 12.4, 82.3, 14.8),
        ("parse (20d)", 38.6, 113.3, 136.2),
        ("format (19d)", 52.2, 95.1, 59.2),
        ("cmp (19d)", 2.6, 4.5, 2.0),
    ]
    bar_x = px + 94
    bar_w = pw - 166
    ry = py + 36
    for label, lv, nv, jv in d19:
        parts.append(text_el(bar_x - 8, ry + 18, label, size=10.5, fill=t["label"], weight="600", anchor="end"))
        for idx, (val, col) in enumerate([(lv, t["lex"]), (nv, t["peer3"]), (jv, t["peer2"])]):
            by = ry + idx * 10.5
            bw = max(3.0, (val / 155.0) * bar_w)
            parts.append(f'  <rect x="{bar_x:.1f}" y="{by:.1f}" width="{bw:.1f}" height="8.5" rx="2" fill="{col}"/>')
            parts.append(text_el(bar_x + bw + 5, by + 7.5, f"{val:.1f} ns", size=9.2, fill=t["val"] if idx == 0 else t["val_muted"], weight="700" if idx == 0 else "400"))
        ry += 39

    # Right panel: 37/38-digit ops (Lexell vs Java BigDecimal)
    px, py, pw, ph = 450, 84, 368, 274
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "37–38 Digit Operations vs Java BigDecimal", size=12, fill=t["title"], weight="600"))
    d38 = [
        ("add (37d)", 10.1, 19.4, "1.9× faster"),
        ("mul (19d)", 16.3, 22.7, "1.4× faster"),
        ("parse (38d)", 52.4, 275.2, "5.3× faster"),
        ("format (38d)", 88.7, 309.1, "3.5× faster"),
    ]
    bar_x = px + 98
    bar_w = pw - 178
    ry = py + 48
    for label, lv, jv, badge in d38:
        parts.append(text_el(bar_x - 8, ry + 11, label, size=10.5, fill=t["label"], weight="600", anchor="end"))
        parts.append(text_el(bar_x - 8, ry + 24, badge, size=9.5, fill=t["badge_fg"], weight="600", anchor="end"))
        lw = max(4.0, (lv / 335.0) * bar_w)
        jw = max(4.0, (jv / 335.0) * bar_w)
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry:.1f}" width="{lw:.1f}" height="12" rx="3" fill="{t["lex"]}"/>')
        parts.append(text_el(bar_x + lw + 6, ry + 10, f"{lv:.1f} ns", size=10.5, fill=t["val"], weight="700"))
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry+16:.1f}" width="{jw:.1f}" height="12" rx="3" fill="{t["peer2"]}"/>')
        parts.append(text_el(bar_x + jw + 6, ry + 26, f"{jv:.1f} ns", size=10.5, fill=t["val_muted"]))
        ry += 55

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexell_commands_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 336
    parts = [
        text_el(22, 30, "Command-Line Tools — Lexell vs GNU grep / sort / tail, ripgrep & eza", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Wall time in milliseconds at fixed 3.8 GHz (best of 5, each row scaled to its reference tool) — lower is better", size=11.5, fill=t["sub"]),
        draw_legend([("Lexell (native -O)", t["lex"]), ("System tool (GNU grep / sort / tail / eza 0.23.5)", t["peer1"])], 22, 70, t),
    ]

    # Left panel: 100 MB text tools (grep, sort, tail)
    px, py, pw, ph = 22, 84, 412, 232
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "100 MB Text Tools vs GNU", size=12, fill=t["title"], weight="600"))
    txt_rows = [
        ("grep -c", 38.3, 103.4, "2.7× faster (rg 35.7)"),
        ("grep -o -w", 266.0, 402.9, "1.5× faster"),
        ("sort (100 MB)", 95.5, 292.9, "3.1× faster"),
        ("tail -n 5", 0.7, 0.7, "level (0.7 vs 0.7)"),
    ]
    bar_x = px + 114
    bar_w = pw - 196
    ry = py + 40
    for label, lv, rv, note in txt_rows:
        scale = max(lv, rv)
        parts.append(text_el(bar_x - 8, ry + 11, label, size=10.5, fill=t["label"], weight="600", anchor="end"))
        parts.append(text_el(bar_x - 8, ry + 23, note, size=9.2, fill=t["badge_fg"], weight="600", anchor="end"))
        lw = max(4.0, (lv / scale) * bar_w)
        rw = max(4.0, (rv / scale) * bar_w)
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry:.1f}" width="{lw:.1f}" height="11" rx="2.5" fill="{t["lex"]}"/>')
        parts.append(text_el(bar_x + lw + 6, ry + 9.5, f"{lv:.1f} ms", size=10, fill=t["val"], weight="700"))
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry+15:.1f}" width="{rw:.1f}" height="11" rx="2.5" fill="{t["peer1"]}"/>')
        parts.append(text_el(bar_x + rw + 6, ry + 24.5, f"{rv:.1f} ms", size=10, fill=t["val_muted"]))
        ry += 46

    # Right panel: eza & Markdown (cmark)
    px, py, pw, ph = 450, 84, 368, 232
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "Directory Listing (eza) & Markdown (cmark)", size=12, fill=t["title"], weight="600"))
    misc_rows = [
        ("eza -T /usr/share", 409.2, 1193.5, "2.9× faster"),
        ("eza -l /usr/lib", 22.8, 44.8, "2.0× faster"),
        ("cmark examples", 369.0, 423.0, "1.15× faster"),
        ("cmark repo MD", 229.0, 239.0, "1.04× faster"),
    ]
    bar_x = px + 114
    bar_w = pw - 194
    ry = py + 40
    for label, lv, rv, note in misc_rows:
        scale = max(lv, rv)
        parts.append(text_el(bar_x - 8, ry + 11, label, size=10.5, fill=t["label"], weight="600", anchor="end"))
        parts.append(text_el(bar_x - 8, ry + 23, note, size=9.2, fill=t["badge_fg"], weight="600", anchor="end"))
        lw = max(4.0, (lv / scale) * bar_w)
        rw = max(4.0, (rv / scale) * bar_w)
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry:.1f}" width="{lw:.1f}" height="11" rx="2.5" fill="{t["lex"]}"/>')
        lfmt = f"{lv:.0f} ms" if lv >= 100 else f"{lv:.1f} ms"
        rfmt = f"{rv:.0f} ms" if rv >= 100 else f"{rv:.1f} ms"
        parts.append(text_el(bar_x + lw + 6, ry + 9.5, lfmt, size=10, fill=t["val"], weight="700"))
        parts.append(f'  <rect x="{bar_x:.1f}" y="{ry+15:.1f}" width="{rw:.1f}" height="11" rx="2.5" fill="{t["peer1"]}"/>')
        parts.append(text_el(bar_x + rw + 6, ry + 24.5, rfmt, size=10, fill=t["val_muted"]))
        ry += 46

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexdb_jsonbench_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 330
    parts = [
        text_el(22, 30, "LexDB vs PostgreSQL 18.6 — JSONBench (Bluesky events in one JSONB column)", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Total wall time of the 5 queries in seconds; LexDB on 1 core, fixed 3.8 GHz; each size scaled to its longest bar — lower is better", size=11.5, fill=t["sub"]),
        draw_legend([("LexDB", t["lex"]), ("LexDB compressed", t["lex_cold"]), ("PostgreSQL 1 core", t["peer1"]), ("PostgreSQL 4 proc", t["peer2"])], 22, 70, t),
    ]
    panels = [
        (22, "Warm cache", [("1M documents", [0.835, 0.774, 2.284, 1.976]), ("10M documents", [9.33, 8.43, 23.37, 16.36])]),
        (430, "Disk-cold (page cache dropped before every run)", [("1M documents", [3.20, 2.23, 21.56, 21.21]), ("10M documents", [32.69, 24.10, 218.53, 179.02])]),
    ]
    cols = [t["lex"], t["lex_cold"], t["peer1"], t["peer2"]]
    for px, ptitle, groups in panels:
        py, pw, ph = 84, 388, 226
        parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
        parts.append(text_el(px + 14, py + 22, ptitle, size=12.5, fill=t["title"], weight="600"))
        bar_x = px + 112
        bar_w = pw - 186
        ry = py + 40
        for gname, vals in groups:
            scale = max(vals)
            best_pg = min(vals[2], vals[3])
            parts.append(text_el(bar_x - 10, ry + 12, gname, size=11, fill=t["label"], weight="700", anchor="end"))
            parts.append(text_el(bar_x - 10, ry + 26, f"{best_pg / vals[0]:.2f}× faster", size=10, fill=t["badge_fg"], weight="600", anchor="end"))
            parts.append(text_el(bar_x - 10, ry + 39, f"({best_pg / vals[1]:.2f}× compressed)", size=9.5, fill=t["badge_fg"], weight="500", anchor="end"))
            for k, v in enumerate(vals):
                bw = max(4.0, (v / scale) * bar_w)
                y = ry + k * 21
                parts.append(f'  <rect x="{bar_x:.1f}" y="{y:.1f}" width="{bw:.1f}" height="15" rx="3" fill="{cols[k]}"/>')
                parts.append(text_el(bar_x + bw + 6, y + 12, f"{v:,.2f} s", size=10.5, fill=t["val"] if k < 2 else t["val_muted"], weight="700" if k < 2 else "400"))
            ry += 92
    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexdb_jsonout_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 348
    parts = [
        text_el(22, 30, "LexDB vs PostgreSQL 18.6 — Building JSON from TPC-H SF1 tables", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Wall time per query in ms; LexDB 1 core vs PostgreSQL 1 core (4 processes within 3%); each row scaled to its longer bar — lower is better", size=11.5, fill=t["sub"]),
        draw_legend([("LexDB", t["lex"]), ("PostgreSQL 18.6 (1 core)", t["peer1"])], 22, 70, t),
    ]
    panels = [
        (22, "API pages (customers 1000–1009, one day)", [
            ("q1 row as JSON", 0.6, 1.4), ("q3 flat object", 1.1, 2.7), ("q5 order + lines", 1.6, 2.7),
            ("q7 cust→order→line", 2.1, 2.8), ("q9 one array", 0.5, 1.3)]),
        (430, "Bulk exports (thousands of documents)", [
            ("q2 row as JSONB", 89.2, 450.2), ("q4 flat object", 167.5, 683.0), ("q6 order + lines", 166.0, 219.8),
            ("q8 cust→order→line", 736.9, 726.5), ("q10 one array", 188.4, 169.1)]),
    ]
    for px, ptitle, rows in panels:
        py, pw, ph = 84, 388, 244
        parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
        parts.append(text_el(px + 14, py + 22, ptitle, size=12.5, fill=t["title"], weight="600"))
        bar_x = px + 132
        bar_w = pw - 206
        ry = py + 38
        for label, lv, pv in rows:
            scale = max(lv, pv)
            r = pv / lv
            badge = f"{r:.2f}× faster" if r >= 1 else f"{1 / r:.2f}× slower"
            parts.append(text_el(bar_x - 10, ry + 12, label, size=11, fill=t["label"], weight="600", anchor="end"))
            parts.append(text_el(bar_x - 10, ry + 26, badge, size=10, fill=t["badge_fg"] if r >= 1 else t["val_muted"], weight="600", anchor="end"))
            lw = max(4.0, (lv / scale) * bar_w)
            pw_bar = max(4.0, (pv / scale) * bar_w)
            fmt = (lambda v: f"{v:.1f} ms") if scale < 10 else (lambda v: f"{v:,.0f} ms")
            parts.append(f'  <rect x="{bar_x:.1f}" y="{ry:.1f}" width="{lw:.1f}" height="13" rx="3" fill="{t["lex"]}"/>')
            parts.append(text_el(bar_x + lw + 6, ry + 10.5, fmt(lv), size=11, fill=t["val"], weight="700"))
            parts.append(f'  <rect x="{bar_x:.1f}" y="{ry+16:.1f}" width="{pw_bar:.1f}" height="13" rx="3" fill="{t["peer1"]}"/>')
            parts.append(text_el(bar_x + pw_bar + 6, ry + 26.5, fmt(pv), size=11, fill=t["val_muted"]))
            ry += 40
    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexell_xml_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 420
    parts = [
        text_el(22, 30, "XML Library — Lexell vs Go & Rust (quick-xml / roxmltree)", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Wall time (ms, best of 5/3 runs) and peak RSS (MB via fork getrusage; catalogs at 3.8 GHz) — lower is better", size=11.5, fill=t["sub"]),
        draw_legend([
            ("Lexell (-O)", t["lex"]),
            ("Go encoding/xml", t["peer2"]),
            ("Rust (quick-xml / roxmltree)", t["peer1"]),
        ], 22, 70, t),
    ]

    def draw_group_panel(px: int, py: int, pw: int, ph: int, heading: str, groups):
        parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
        parts.append(text_el(px + 14, py + 22, heading, size=12, fill=t["title"], weight="600"))
        bar_x = px + 130
        bar_w = pw - 204
        ry = py + 42
        for label, note, rows in groups:
            scale = max(v for v, _, _, _ in rows if v is not None)
            parts.append(text_el(bar_x - 8, ry + 18, label, size=10.5, fill=t["label"], weight="700", anchor="end"))
            parts.append(text_el(bar_x - 8, ry + 31, note, size=9.5, fill=t["badge_fg"], weight="600", anchor="end"))
            for k, (val, vstr, col, bold) in enumerate(rows):
                y = ry + k * 14.5
                if val is None:
                    parts.append(text_el(bar_x, y + 9.5, vstr, size=9.5, fill=t["val_muted"]))
                    continue
                bw = max(4.0, (val / scale) * bar_w)
                parts.append(f'  <rect x="{bar_x:.1f}" y="{y:.1f}" width="{bw:.1f}" height="11" rx="2.5" fill="{col}"/>')
                parts.append(text_el(bar_x + bw + 5, y + 9.0, vstr, size=9.5, fill=t["val"] if bold else t["val_muted"], weight="700" if bold else "400"))
            ry += 68

    time_groups = [
        ("gigantic.svg", "dom: 2.6× Rust · 8.8× Go", [
            (0.98, "0.98 ms", t["lex"], True),
            (8.64, "8.64 ms", t["peer2"], False),
            (2.52, "2.52 ms", t["peer1"], False),
        ]),
        ("text.xml (DTD)", "dom: 52× vs roxmltree", [
            (1.24, "1.24 ms", t["lex"], True),
            (None, "err (custom DTD)", t["peer2"], False),
            (64.95, "64.95 ms", t["peer1"], False),
        ]),
        ("catalog_100k", "write: 2.1× faster Go", [
            (95.70, "95.7 ms", t["lex"], True),
            (197.95, "198.0 ms", t["peer2"], False),
            (69.42, "69.4 ms", t["peer1"], False),
        ]),
        ("catalog_100k", "dom: 1.10× vs Go", [
            (715.73, "715.7 ms", t["lex"], True),
            (650.65, "650.7 ms", t["peer2"], False),
            (215.51, "215.5 ms", t["peer1"], False),
        ]),
    ]
    rss_groups = [
        ("huge.xml", "dom (0.80 MB)", [
            (6.2, "6.2 MB", t["lex"], True),
            (9.2, "9.2 MB", t["peer2"], False),
            (6.5, "6.5 MB", t["peer1"], False),
        ]),
        ("catalog_3k", "dom (0.72 MB NS)", [
            (8.3, "8.3 MB", t["lex"], True),
            (13.4, "13.4 MB", t["peer2"], False),
            (11.4, "11.4 MB", t["peer1"], False),
        ]),
        ("catalog_100k", "stream (24.30 MB)", [
            (54.2, "54.2 MB", t["lex"], True),
            (53.0, "53.0 MB", t["peer2"], False),
            (26.4, "26.4 MB", t["peer1"], False),
        ]),
        ("catalog_100k", "dom · 30% < Go", [
            (242.8, "242.8 MB", t["lex"], True),
            (348.9, "348.9 MB", t["peer2"], False),
            (202.8, "202.8 MB", t["peer1"], False),
        ]),
    ]

    draw_group_panel(22, 84, 390, 318, "Wall Time (ms, lower is better)", time_groups)
    draw_group_panel(428, 84, 390, 318, "Peak RSS Memory (MB, lower is better)", rss_groups)
    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexjs_size_chart(theme_name: str) -> str:
    import math
    t = THEMES[theme_name]
    w, h = 840, 508
    parts = [
        text_el(22, 30, "LexJS — Codebase, Binary Size & Clean Build Time", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Comparing LexJS against QuickJS, Mozilla SpiderMonkey 140, and Node.js / V8 (Linux x86-64)", size=11.5, fill=t["sub"]),
        draw_legend([
            ("LexJS", t["lex"]),
            ("QuickJS", t["peer2"]),
            ("SpiderMonkey 140", t["peer4"]),
            ("V8 (Node.js)", t["peer3"]),
        ], 22, 70, t),
    ]

    # Left panel: Source Codebase Size (LOC)
    px, py, pw, ph = 22, 84, 398, 224
    parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px + 14, py + 22, "Source Code Size (lines, lower is smaller)", size=12.0, fill=t["title"], weight="700"))

    left = px + 114
    right = px + pw - 96
    bar_span = right - left
    max_loc = 2_050_000.0
    grid_top = py + 36
    grid_bot = py + 152
    for tick, label in [(0, "0"), (500_000, "500K"), (1_000_000, "1M"), (1_500_000, "1.5M"), (2_000_000, "2M")]:
        tx = left + (tick / max_loc) * bar_span
        parts.append(f'  <line x1="{tx:.1f}" y1="{grid_top}" x2="{tx:.1f}" y2="{grid_bot}" stroke="{t["grid"]}" stroke-width="1"/>')
        parts.append(text_el(tx, grid_bot + 14, label, size=9.5, fill=t["sub"], anchor="middle"))

    loc_rows = [
        ("LexJS (24 files)", 117_289, 122_731, t["lex"], True, "117K / 123K*"),
        ("QuickJS", 82_256, 133_771, t["peer2"], False, "82.3K / 134K*"),
        ("SpiderMonkey 140", 1_213_011, 1_340_877, t["peer4"], False, "1.21M / 1.34M†"),
        ("V8 (Node.js 26)", 1_334_748, 1_936_216, t["peer3"], False, "1.33M / 1.94M‡"),
    ]
    ry = grid_top + 6
    for rlabel, val, ext_val, col, bold, vtxt in loc_rows:
        bh = 19.0
        parts.append(text_el(left - 8, ry + 13, rlabel, size=10.5, fill=t["label"], weight="600" if bold else "400", anchor="end"))
        if ext_val > val:
            ew = max(2.0, (ext_val / max_loc) * bar_span)
            parts.append(f'  <rect x="{left:.1f}" y="{ry:.1f}" width="{ew:.1f}" height="{bh:.1f}" rx="3" fill="{col}" fill-opacity="0.30"/>')
        bw = max(3.0, (val / max_loc) * bar_span)
        parts.append(f'  <rect x="{left:.1f}" y="{ry:.1f}" width="{bw:.1f}" height="{bh:.1f}" rx="3" fill="{col}"/>')
        label_x = left + (max(ew if ext_val > val else 0.0, bw)) + 6
        parts.append(text_el(label_x, ry + 13, vtxt, size=9.6, fill=t["val"] if bold else t["val_muted"], weight="700" if bold else "500"))
        ry += 27
    parts.append(text_el(px + 14, py + ph - 40, "*Core / incl. intl (LexJS: 117.3K core + 5.4K intl; QuickJS: 82.3K + 51.5K).", size=9.4, fill=t["sub"]))
    parts.append(text_el(px + 14, py + ph - 26, "†SpiderMonkey 140: C++/C/Rust excl. wasm / incl. wasm (no tests).", size=9.4, fill=t["sub"]))
    parts.append(text_el(px + 14, py + ph - 12, "‡V8 (Node 26): x64 JS-only / all targets + Wasm.", size=9.4, fill=t["sub"]))

    # Right panel: Executable Binary Size (MB)
    bx, by, bw_p, bh_p = 432, 84, 386, 224
    parts.append(f'  <rect x="{bx}" y="{by}" width="{bw_p}" height="{bh_p}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(bx + 14, by + 22, "CLI Binary Size (MB, lower is smaller)", size=12.0, fill=t["title"], weight="700"))

    bleft = bx + 116
    bright = bx + bw_p - 86
    bspan = bright - bleft
    max_mb = 155.0
    for tick, label in [(0, "0"), (50, "50"), (100, "100"), (150, "150 MB")]:
        tx = bleft + (tick / max_mb) * bspan
        parts.append(f'  <line x1="{tx:.1f}" y1="{grid_top}" x2="{tx:.1f}" y2="{grid_bot}" stroke="{t["grid"]}" stroke-width="1"/>')
        parts.append(text_el(tx, grid_bot + 14, label, size=9.5, fill=t["sub"], anchor="middle"))

    bin_rows = [
        ("QuickJS (stripped)", 2.9, 0.0, t["peer2"], False, "2.9 MB"),
        ("LexJS (stripped)", 4.9, 0.0, t["lex"], True, "4.9 MB"),
        ("SpiderMonkey 140", 35.0, 71.0, t["peer4"], False, "35 MB (71 MB*)"),
        ("Node.js (V8 26)", 146.0, 0.0, t["peer3"], False, "146 MB"),
    ]
    ry = grid_top + 6
    for rlabel, val, ext_val, col, bold, vtxt in bin_rows:
        bh = 19.0
        parts.append(text_el(bleft - 8, ry + 13, rlabel, size=10.5, fill=t["label"], weight="600" if bold else "400", anchor="end"))
        if ext_val > val:
            ew = max(2.0, (ext_val / max_mb) * bspan)
            parts.append(f'  <rect x="{bleft:.1f}" y="{ry:.1f}" width="{ew:.1f}" height="{bh:.1f}" rx="3" fill="{col}" fill-opacity="0.30"/>')
        bw = max(3.0, (val / max_mb) * bspan)
        parts.append(f'  <rect x="{bleft:.1f}" y="{ry:.1f}" width="{bw:.1f}" height="{bh:.1f}" rx="3" fill="{col}"/>')
        label_x = bleft + (max(ew if ext_val > val else 0.0, bw)) + 6
        parts.append(text_el(label_x, ry + 13, vtxt, size=9.8, fill=t["val"] if bold else t["val_muted"], weight="700" if bold else "500"))
        ry += 27
    parts.append(text_el(bx + 14, by + bh_p - 26, "*SpiderMonkey 140: 35 MB js140 + 36 MB libmozjs-140.so.", size=9.4, fill=t["sub"]))
    parts.append(text_el(bx + 14, by + bh_p - 12, "LexJS ships as a single self-contained executable (4.9 MB stripped).", size=9.4, fill=t["sub"]))

    # Bottom panel: Clean Release Build Time (log scale, seconds)
    tx_p, ty_p, tw_p, th_p = 22, 322, 796, 170
    parts.append(f'  <rect x="{tx_p}" y="{ty_p}" width="{tw_p}" height="{th_p}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(tx_p + 14, ty_p + 22, "Clean Release Build Time (log scale, lower is faster)", size=12.0, fill=t["title"], weight="700"))

    t_left = tx_p + 150
    t_right = tx_p + tw_p - 208
    t_span = t_right - t_left
    lo_s, hi_s = 1.0, 1200.0
    t_top = ty_p + 34
    t_bot = ty_p + 114

    def log_x(sec: float) -> float:
        return t_left + ((math.log10(sec) - math.log10(lo_s)) / (math.log10(hi_s) - math.log10(lo_s))) * t_span

    for sec, label in [(1, "1s"), (3, "3s"), (10, "10s"), (30, "30s"), (60, "1m"), (180, "3m"), (600, "10m")]:
        lx = log_x(sec)
        parts.append(f'  <line x1="{lx:.1f}" y1="{t_top}" x2="{lx:.1f}" y2="{t_bot}" stroke="{t["grid"]}" stroke-width="1"/>')
        parts.append(text_el(lx, t_bot + 13, label, size=9.5, fill=t["sub"], anchor="middle"))

    build_rows = [
        ("LexJS (-O, 1 core)", 4.62, 0.0, t["lex"], True, "4.62 s  (3.21 s no -O · ~25K LOC/s)"),
        ("SpiderMonkey 140*", 300.0, 600.0, t["peer4"], False, "~5–10+ min  (all cores, est.*)"),
        ("V8 standalone d8*", 300.0, 900.0, t["peer3"], False, "~5–15+ min  (all cores, est.*)"),
    ]
    ry = t_top + 6
    for rlabel, v_lo, v_hi, col, bold, vtxt in build_rows:
        bh = 18.0
        parts.append(text_el(t_left - 10, ry + 13, rlabel, size=10.5, fill=t["label"], weight="600" if bold else "400", anchor="end"))
        if v_hi > v_lo:
            ew = max(3.0, log_x(v_hi) - t_left)
            parts.append(f'  <rect x="{t_left:.1f}" y="{ry:.1f}" width="{ew:.1f}" height="{bh:.1f}" rx="3" fill="{col}" fill-opacity="0.30"/>')
            lx_end = t_left + ew
        else:
            lx_end = log_x(v_lo)
        bw = max(3.0, log_x(v_lo) - t_left)
        parts.append(f'  <rect x="{t_left:.1f}" y="{ry:.1f}" width="{bw:.1f}" height="{bh:.1f}" rx="3" fill="{col}"/>')
        parts.append(text_el(lx_end + 8, ry + 13, vtxt, size=9.6, fill=t["val"] if bold else t["val_muted"], weight="700" if bold else "500"))
        ry += 25
    parts.append(text_el(tx_p + 14, ty_p + th_p - 24, "*LexJS timed locally (single-threaded lxlc, zero cache; full browser bench-speedometer3 -O: 6.99 s).", size=9.3, fill=t["sub"]))
    parts.append(text_el(tx_p + 14, ty_p + th_p - 10, "SM/V8: typical clean release compile ranges on modern 8–16 core CPUs (excluding 10–15 GB fetch/sync).", size=9.3, fill=t["sub"]))

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexjs_bench_chart(theme_name: str) -> str:
    t = THEMES[theme_name]
    w, h = 840, 448
    parts = [
        text_el(22, 30, "LexJS — JavaScript Benchmark Comparison", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Measured on the same Linux x86-64 machine at fixed 3.8 GHz (cpu-boost off) with unmodified suites (2 Jan 2027)", size=11.5, fill=t["sub"]),
        draw_legend([
            ("LexJS", t["lex"]),
            ("SpiderMonkey 140", t["peer4"]),
            ("V8 JIT (Node 26)", t["peer3"]),
        ], 22, 70, t),
    ]

    def draw_mini_panel(mx, my, mw, mh, title, rows, max_v, sub_note):
        parts.append(f'  <rect x="{mx}" y="{my}" width="{mw}" height="{mh}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
        parts.append(text_el(mx + 14, my + 22, title, size=11.6, fill=t["title"], weight="700"))
        bleft = mx + 98
        bspan = mw - 180
        cy = my + 40
        for rname, rval, col, bold, rtxt in rows:
            bh = 22.0
            parts.append(text_el(bleft - 8, cy + 15.0, rname, size=10.4, fill=t["label"], weight="600" if bold else "400", anchor="end"))
            bw = max(3.0, (rval / max_v) * bspan)
            parts.append(f'  <rect x="{bleft:.1f}" y="{cy:.1f}" width="{bw:.1f}" height="{bh:.1f}" rx="3" fill="{col}"/>')
            parts.append(text_el(bleft + bw + 6, cy + 15.0, rtxt, size=10.0, fill=t["val"] if bold else t["val_muted"], weight="700" if bold else "500"))
            cy += 34
        parts.append(text_el(mx + 14, my + mh - 12, sub_note, size=9.5, fill=t["sub"]))

    draw_mini_panel(
        22, 84, 392, 168,
        "Octane 2.0 Geomean (higher ↑)",
        [
            ("LexJS", 76_172, t["lex"], True, "76,172"),
            ("SpiderMonkey", 40_151, t["peer4"], False, "40,151"),
            ("V8 JIT", 74_627, t["peer3"], False, "74,627"),
        ],
        82_000.0,
        "1.90× SM (15/17) · 102.1% of V8 JIT"
    )
    draw_mini_panel(
        426, 84, 392, 168,
        "SunSpider 1.0.2 Total (lower ↓)",
        [
            ("LexJS", 135.7, t["lex"], True, "135.7 ms"),
            ("SpiderMonkey", 101.0, t["peer4"], False, "101.0 ms"),
            ("V8 JIT", 150.3, t["peer3"], False, "150.3 ms"),
        ],
        168.0,
        "1.11× faster than V8 JIT (17/26)"
    )
    draw_mini_panel(
        22, 266, 392, 168,
        "AreWeFastYet Geomean (lower ↓)",
        [
            ("LexJS", 6.43, t["lex"], True, "6.43 ms"),
            ("SpiderMonkey", 15.14, t["peer4"], False, "15.1 ms"),
            ("V8 JIT", 6.67, t["peer3"], False, "6.67 ms"),
        ],
        17.0,
        "2.36× SM (14/14) · 1.04× faster than V8 JIT"
    )
    draw_mini_panel(
        426, 266, 392, 168,
        "JetStream 2.2 Geomean (higher ↑)",
        [
            ("LexJS", 131.85, t["lex"], True, "131.85"),
            ("SpiderMonkey", 137.00, t["peer4"], False, "137.00"),
            ("V8 JIT", 211.70, t["peer3"], False, "211.70"),
        ],
        235.0,
        "96% SM (1.13× non-WTB) · 27/27 pass (138.75 vs SM 146.91)"
    )

    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexell_cells_chart(theme_name: str) -> str:
    """Cells vs C pthreads and two-process OS pipes, fixed 3.8 GHz, 2026-12-21
    (lexell/docs/lang/cells.md). 1M integer ping-pong round trips and 1M 16-byte
    messages (latency, ns each, lower is better), and a 1 GiB arena pipeline
    (1024 x 1 MiB, GB/s, higher is better). Bars use log-scale axes so the
    small and large contenders are both readable; labels are exact values."""
    t = THEMES[theme_name]
    w, h = 860, 590
    parts = [
        text_el(22, 30, "Cells vs Threads & Processes: Latency and Throughput", size=15.5, fill=t["title"], weight="700"),
        text_el(22, 48, "Fixed 3.8 GHz · same protocols and payloads · latency: ns per operation, lower is better (log scale) · throughput: GB/s, higher is better (log scale)", size=10.5, fill=t["sub"]),
        draw_legend([
            ("Cells (native -O)", t["lex"]),
            ("C pthreads: mutex + condvar", t["peer1"]),
            ("C pthreads: atomic SPSC ring", t["peer2"]),
            ("Two processes: OS pipes", t["peer3"]),
        ], 22, 69, t),
    ]
    left = 252
    right = 718
    span = right - left
    contenders = [
        ("Cells", t["lex"]),
        ("C mutex+condvar", t["peer1"]),
        ("C atomic SPSC", t["peer2"]),
        ("OS pipes", t["peer3"]),
    ]

    def logw(v: float, lo: float, hi: float) -> float:
        import math
        return max(0.02, min(1.0, (math.log10(v) - math.log10(lo)) / (math.log10(hi) - math.log10(lo)))) * span

    def panel(py: int, ph: int, title: str, rows, lo: float, hi: float, fmt) -> None:
        parts.append(f'  <rect x="22" y="{py}" width="816" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
        parts.append(text_el(36, py + 22, title, size=12.5, fill=t["title"], weight="700"))
        top = py + 38
        bottom = py + ph - 30
        k = 0
        while lo * (10 ** k) <= hi * 1.0001:
            tick = lo * (10 ** k)
            tx = left + (logw(tick, lo, hi) / span) * span
            parts.append(f'  <line x1="{tx:.1f}" y1="{top}" x2="{tx:.1f}" y2="{bottom}" stroke="{t["grid"]}" stroke-width="1"/>')
            label = f"{tick:,.0f}" if tick >= 1 else f"{tick:g}"
            parts.append(text_el(tx, bottom + 18, label, size=10.0, fill=t["sub"], anchor="middle"))
            k += 1
        ry = top + 8
        for gname, vals in rows:
            bh, gap = 13.0, 3.5
            gh = len(vals) * bh + (len(vals) - 1) * gap
            parts.append(text_el(left - 12, ry + gh / 2 + 4, gname, size=12.0, fill=t["label"], weight="600", anchor="end"))
            for idx, val in enumerate(vals):
                col = contenders[idx][1]
                by = ry + idx * (bh + gap)
                bw = logw(val, lo, hi)
                parts.append(f'  <rect x="{left:.1f}" y="{by:.1f}" width="{bw:.1f}" height="{bh:.1f}" rx="3" fill="{col}"/>')
                parts.append(text_el(left + bw + 7, by + bh - 2.5, fmt(val), size=10.5,
                                     fill=t["val"] if idx == 0 else t["val_muted"], weight="700" if idx == 0 else "500"))
            ry += gh + 24

    panel(88, 250, "Latency — ns per operation, lower is better (log scale)", [
        ("1M int ping-pong round trips", [182.7, 6162.0, 225.7, 6421.0]),
        ("1M 16-byte messages", [42.03, 108.91, 32.90, 504.75]),
    ], 10.0, 10000.0, lambda v: f"{v:,.1f} ns" if v < 100 else f"{v:,.0f} ns")

    panel(350, 170, "Throughput — 1 GiB arena pipeline (1024 × 1 MiB), GB/s, higher is better (log scale)", [
        ("1 GiB arena pipeline", [1898.7, 775.0, 8510.0, 3.034]),
    ], 1.0, 10000.0, lambda v: f"{v:,.0f} GB/s" if v >= 10 else f"{v:.1f} GB/s")

    parts.append(text_el(22, 552, "Cells: 33.7× lower ping-pong latency than mutex+condvar queues and 35.1× lower than two-process OS pipes; 2.6×/12× on 16-byte messages.", size=10.5, fill=t["badge_fg"], weight="600"))
    parts.append(text_el(22, 570, "The hand-written C11 atomic SPSC ring is faster on the two throughput rows; Cells adds typed payloads, handle ownership and fault containment.", size=10.0, fill=t["val_muted"]))
    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexfs_bench_chart(theme_name: str) -> str:
    """LexFS Core v1 (full CNSA 2.0) vs KVM ext4 (C, unencrypted), KVM btrfs (Lexell),
    and Bare-Metal Host Linux 7.3.10 btrfs (dm-crypt NVMe) — 3-run medians from
    lexell/lexkernel/benchmarks/bench_lexfs.py."""
    t = THEMES[theme_name]
    w, h = 880, 560
    parts = [
        text_el(22, 30, "LexFS Core v1 (Full CNSA 2.0) vs KVM ext4, KVM btrfs & Bare-Metal Linux 7.3 btrfs", size=15.0, fill=t["title"], weight="700"),
        text_el(22, 48, "3-run medians (AMD Ryzen 7 8745HS, 2-vCPU KVM vs bare-metal host dm-crypt NVMe) · AES-256-GCM + SHA-384 Merkle + ML-DSA-87 + 2 barriers always on", size=10.8, fill=t["sub"]),
        draw_legend([
            ("LexFS Core v1 (CNSA 2.0)", t["lex"]),
            ("KVM ext4 (C, unencrypted)", t["peer1"]),
            ("KVM btrfs (Lexell)", t["peer2"]),
            ("Host Linux 7.3 btrfs (bare metal)", t["peer3"]),
        ], 22, 70, t),
    ]

    # Top row: 2 side-by-side Throughput panels (linear scales!)
    def draw_hbar_panel(px, py, pw, ph, title, rows, max_val, ticks, tick_fmt, val_fmt):
        parts.append(f'  <rect x="{px}" y="{py}" width="{pw}" height="{ph}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
        parts.append(text_el(px + 14, py + 22, title, size=12.0, fill=t["title"], weight="700"))
        lbl_w = 132
        bleft = px + lbl_w
        bright = px + pw - 74
        bspan = bright - bleft
        top = py + 36
        bottom = py + ph - 26
        for tk in ticks:
            tx = bleft + (tk / max_val) * bspan
            parts.append(f'  <line x1="{tx:.1f}" y1="{top}" x2="{tx:.1f}" y2="{bottom}" stroke="{t["grid"]}" stroke-width="1"/>')
            parts.append(text_el(tx, bottom + 15, tick_fmt(tk), size=9.5, fill=t["sub"], anchor="middle"))
        ry = top + 6
        row_step = (bottom - top - 8) / len(rows)
        for rname, rsub, vals in rows:
            bh, gap = 8.5, 2.2
            gh = len(vals) * bh + (len(vals) - 1) * gap
            cy = ry + gh / 2
            parts.append(text_el(bleft - 10, cy - 1, rname, size=11.0, fill=t["label"], weight="600", anchor="end"))
            parts.append(text_el(bleft - 10, cy + 12, rsub, size=9.2, fill=t["badge_fg"], weight="600", anchor="end"))
            for idx, (val, col) in enumerate(vals):
                by = ry + idx * (bh + gap)
                bw = max(2.0, min(bspan, (val / max_val) * bspan))
                parts.append(f'  <rect x="{bleft:.1f}" y="{by:.1f}" width="{bw:.1f}" height="{bh:.1f}" rx="2.2" fill="{col}"/>')
                parts.append(text_el(bleft + bw + 5, by + bh - 0.8, val_fmt(val), size=9.5,
                                     fill=t["val"] if idx == 0 else t["val_muted"], weight="700" if idx == 0 else "400"))
            ry += row_step

    # Panel 1 (Top-Left): Read & mmap 4M Throughput (MB/s, higher ↑)
    draw_hbar_panel(
        22, 86, 466, 224,
        "Read & Zero-Copy mmap Throughput (MB/s, higher ↑)",
        [
            ("Seq Read 4M (cold)", "1.84× host · 1.53× btrfs", [
                (5076.0, t["lex"]), (5327.8, t["peer1"]), (3308.8, t["peer2"]), (2753.8, t["peer3"])
            ]),
            ("Seq Read 4M (warm)", "Beats ext4 · 1.06× btrfs", [
                (11678.0, t["lex"]), (11282.9, t["peer1"]), (11031.9, t["peer2"]), (20717.0, t["peer3"])
            ]),
            ("mmap SHARE_RO 4M", "1.11× KVM btrfs", [
                (7921.6, t["lex"]), (10064.3, t["peer1"]), (7150.7, t["peer2"]), (20749.5, t["peer3"])
            ]),
        ],
        22000.0, [0, 5000, 10000, 15000, 20000],
        lambda v: f"{v//1000:.0f}k" if v > 0 else "0",
        lambda v: f"{v:,.0f}"
    )

    # Panel 2 (Top-Right): Write + fsync & Random 8K Read IOPS
    px2, py2, pw2, ph2 = 502, 86, 356, 224
    parts.append(f'  <rect x="{px2}" y="{py2}" width="{pw2}" height="{ph2}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px2 + 14, py2 + 22, "Sync Write (MB/s ↑) & Rand 8K Read (IOPS ↑)", size=12.0, fill=t["title"], weight="700"))
    # Sub-block A: Seq Write 4M + fsync (0..1800 MB/s)
    sw_l, sw_r = px2 + 114, px2 + pw2 - 64
    sw_span = sw_r - sw_l
    parts.append(text_el(sw_l - 8, py2 + 54, "Seq Write 4M", size=11.0, fill=t["label"], weight="600", anchor="end"))
    parts.append(text_el(sw_l - 8, py2 + 67, "+ fsync (MB/s)", size=9.5, fill=t["sub"], anchor="end"))
    parts.append(text_el(sw_l - 8, py2 + 80, "1.83× KVM btrfs", size=9.2, fill=t["badge_fg"], weight="600", anchor="end"))
    for idx, (val, col) in enumerate([(778.2, t["lex"]), (1127.6, t["peer1"]), (424.3, t["peer2"]), (1691.6, t["peer3"])]):
        by = py2 + 39 + idx * 11.2
        bw = max(2.0, (val / 1800.0) * sw_span)
        parts.append(f'  <rect x="{sw_l:.1f}" y="{by:.1f}" width="{bw:.1f}" height="8.8" rx="2.2" fill="{col}"/>')
        parts.append(text_el(sw_l + bw + 5, by + 7.8, f"{val:,.1f}", size=9.5,
                             fill=t["val"] if idx == 0 else t["val_muted"], weight="700" if idx == 0 else "400"))

    parts.append(f'  <line x1="{px2 + 14}" y1="{py2 + 101}" x2="{px2 + pw2 - 14}" y2="{py2 + 101}" stroke="{t["grid"]}" stroke-width="1" stroke-dasharray="3,3"/>')

    # Sub-block B: Rand Read 8K DB (0..1.6M IOPS)
    parts.append(text_el(sw_l - 8, py2 + 128, "Rand Read 8K", size=11.0, fill=t["label"], weight="600", anchor="end"))
    parts.append(text_el(sw_l - 8, py2 + 141, "DB (M IOPS)", size=9.5, fill=t["sub"], anchor="end"))
    parts.append(text_el(sw_l - 8, py2 + 154, "0.7 µs P50 tie", size=9.2, fill=t["badge_fg"], weight="600", anchor="end"))
    for idx, (val, col) in enumerate([(1.106, t["lex"]), (1.154, t["peer1"]), (1.125, t["peer2"]), (1.537, t["peer3"])]):
        by = py2 + 114 + idx * 11.2
        bw = max(2.0, (val / 1.65) * sw_span)
        parts.append(f'  <rect x="{sw_l:.1f}" y="{by:.1f}" width="{bw:.1f}" height="8.8" rx="2.2" fill="{col}"/>')
        parts.append(text_el(sw_l + bw + 5, by + 7.8, f"{val:.2f}M", size=9.5,
                             fill=t["val"] if idx == 0 else t["val_muted"], weight="700" if idx == 0 else "400"))

    parts.append(text_el(px2 + 14, py2 + 190, "Rand Write 8K+fdatasync: 1,497 IOPS (LexFS)", size=10.2, fill=t["val"], weight="600"))
    parts.append(text_el(px2 + 14, py2 + 206, "vs 1,594 (ext4) · 562 (KVM btrfs) · 1,831 (host)", size=9.8, fill=t["sub"]))

    # Bottom row: 2 side-by-side Latency panels (lower ↓)
    # Panel 3 (Bottom-Left): Durable fsync Latency (µs P50, lower ↓)
    draw_hbar_panel(
        22, 324, 412, 184,
        "Durable fsync / fdatasync Latency (µs P50, lower ↓)",
        [
            ("Create 4K + fsync", "Beats ext4 · 2.40× btrfs", [
                (681.4, t["lex"]), (693.0, t["peer1"]), (1637.5, t["peer2"]), (553.6, t["peer3"])
            ]),
            ("Rand Write 8K+sync", "2.67× btrfs · 94% ext4", [
                (660.3, t["lex"]), (607.7, t["peer1"]), (1763.2, t["peer2"]), (538.2, t["peer3"])
            ]),
        ],
        2000.0, [0, 500, 1000, 1500, 2000],
        lambda v: f"{v:,.0f}",
        lambda v: f"{v:,.0f} µs"
    )

    # Panel 4 (Bottom-Right): Metadata Latency (µs P50, lower ↓)
    px4, py4, pw4, ph4 = 448, 324, 410, 184
    parts.append(f'  <rect x="{px4}" y="{py4}" width="{pw4}" height="{ph4}" rx="8" fill="{t["panel"]}" stroke="{t["border"]}" stroke-width="1"/>')
    parts.append(text_el(px4 + 14, py4 + 22, "Metadata Latency (µs P50, lower ↓)", size=12.0, fill=t["title"], weight="700"))
    m_l, m_r = px4 + 126, px4 + pw4 - 66
    m_span = m_r - m_l
    # readdir (0..20 µs)
    parts.append(text_el(m_l - 10, py4 + 56, "readdir() P50", size=11.0, fill=t["label"], weight="600", anchor="end"))
    parts.append(text_el(m_l - 10, py4 + 69, "1.63× btrfs · ties host", size=9.2, fill=t["badge_fg"], weight="600", anchor="end"))
    for idx, (val, col) in enumerate([(9.9, t["lex"]), (8.4, t["peer1"]), (16.1, t["peer2"]), (9.9, t["peer3"])]):
        by = py4 + 38 + idx * 11.2
        bw = max(2.0, (val / 20.0) * m_span)
        parts.append(f'  <rect x="{m_l:.1f}" y="{by:.1f}" width="{bw:.1f}" height="8.8" rx="2.2" fill="{col}"/>')
        parts.append(text_el(m_l + bw + 5, by + 7.8, f"{val:.1f} µs", size=9.5,
                             fill=t["val"] if idx == 0 else t["val_muted"], weight="700" if idx == 0 else "400"))

    parts.append(f'  <line x1="{px4 + 14}" y1="{py4 + 97}" x2="{px4 + pw4 - 14}" y2="{py4 + 97}" stroke="{t["grid"]}" stroke-width="1" stroke-dasharray="3,3"/>')

    # unlink (0..42 µs)
    parts.append(text_el(m_l - 10, py4 + 126, "unlink() P50", size=11.0, fill=t["label"], weight="600", anchor="end"))
    parts.append(text_el(m_l - 10, py4 + 139, "1.56× KVM btrfs", size=9.2, fill=t["badge_fg"], weight="600", anchor="end"))
    for idx, (val, col) in enumerate([(24.3, t["lex"]), (5.9, t["peer1"]), (37.9, t["peer2"]), (17.3, t["peer3"])]):
        by = py4 + 107 + idx * 11.2
        bw = max(2.0, (val / 42.0) * m_span)
        parts.append(f'  <rect x="{m_l:.1f}" y="{by:.1f}" width="{bw:.1f}" height="8.8" rx="2.2" fill="{col}"/>')
        parts.append(text_el(m_l + bw + 5, by + 7.8, f"{val:.1f} µs", size=9.5,
                             fill=t["val"] if idx == 0 else t["val_muted"], weight="700" if idx == 0 else "400"))

    parts.append(text_el(px4 + 14, py4 + 170, "stat() P50: 1.2 µs (beats KVM ext4 1.8 µs, ties KVM btrfs) · 1.0 µs (host)", size=9.6, fill=t["sub"]))

    parts.append(text_el(22, 532, "LexFS beats unencrypted C ext4 on Create 4K+fsync (3.06× P99), Seq Read warm & stat(), hits 778 MB/s sync write & beats KVM btrfs 1.06×–2.67×.", size=10.1, fill=t["badge_fg"], weight="600"))
    parts.append(text_el(22, 548, "Reproduce: cd lexell/lexkernel && python3 benchmarks/bench_lexfs.py --fs ext4,btrfs,lexfs --runs 3", size=9.8, fill=t["val_muted"]))
    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexfs_progression_chart(theme_name: str) -> str:
    """LexFS Core v1 optimization progression: Initial Core v1 -> Host-Parity Wave -> Current main.
    Shows exact speedup multiples across all 9 workloads (log-scale multiplier axis)."""
    import math
    t = THEMES[theme_name]
    w, h = 860, 412
    parts = [
        text_el(22, 30, "Speed Is a Feature: LexFS Core v1 Optimization Progression (4.8× to 448×)", size=15.0, fill=t["title"], weight="700"),
        text_el(22, 48, "Measured speedup from initial Core v1 baseline to current main (Indirect ZIL + stitched VAES-512 + 2-vCPU Cell) — full CNSA 2.0 on", size=11.0, fill=t["sub"]),
        draw_legend([
            ("Initial Core v1 (1×)", t["peer1"]),
            ("Wave 1–2 (ZIL + Ring-0 cache + AVX-512)", t["peer3"]),
            ("Current main (Indirect ZIL + stitched VAES-512 + 2-vCPU Cell)", t["lex"]),
        ], 22, 70, t),
    ]

    rows = [
        # (label, wave2_x, wave3_x, before_str, after_str)
        ("mmap SHARE_RO 4M", 625.6, 447.5, "17.7 MB/s", "7,922 MB/s"),
        ("Rand Read 8K DB", 303.3, 308.6, "3.6k IOPS", "1.11M IOPS"),
        ("Seq Read 4M (warm)", 153.3, 151.9, "76.9 MB/s", "11,678 MB/s"),
        ("unlink() P50", 142.1, 69.6, "1,691 µs", "24.3 µs"),
        ("Seq Read 4M (cold)", 68.0, 64.9, "78.2 MB/s", "5,076 MB/s"),
        ("readdir() P50", 20.7, 34.8, "344.3 µs", "9.9 µs"),
        ("Seq Write 4M + fsync", 13.7, 29.4, "26.5 MB/s", "778.2 MB/s"),
        ("Create 4K + fsync P50", 5.35, 5.09, "3,472 µs", "681.4 µs"),
        ("Rand Write 8K+fdatasync", 4.71, 4.81, "311 IOPS", "1,497 IOPS"),
    ]
    left = 186
    right = 672
    span = right - left
    top = 86
    bottom = 368

    def x_for_mult(m: float) -> float:
        return left + (math.log10(max(1.0, m)) / math.log10(1000.0)) * span

    for tk in [1, 3, 10, 30, 100, 300, 1000]:
        tx = x_for_mult(tk)
        parts.append(f'  <line x1="{tx:.1f}" y1="{top}" x2="{tx:.1f}" y2="{bottom}" stroke="{t["grid"]}" stroke-width="1"/>')
        parts.append(text_el(tx, bottom + 15, f"{tk}×", size=10.0, fill=t["sub"], anchor="middle"))

    ry = top + 8
    step = (bottom - top - 10) / len(rows)
    for name, m2, m3, before_s, after_s in rows:
        parts.append(text_el(left - 12, ry + 13, name, size=11.5, fill=t["label"], weight="600", anchor="end"))
        # Baseline marker (1x)
        parts.append(f'  <rect x="{left:.1f}" y="{ry + 1:.1f}" width="4.0" height="16.0" rx="1.5" fill="{t["peer1"]}"/>')
        # Wave 2 bar (top half, thin)
        w2 = max(4.0, x_for_mult(m2) - left)
        parts.append(f'  <rect x="{left:.1f}" y="{ry + 1:.1f}" width="{w2:.1f}" height="6.0" rx="2" fill="{t["peer3"]}" opacity="0.85"/>')
        # Wave 3 Turbo bar (bottom half, bold)
        w3 = max(4.0, x_for_mult(m3) - left)
        parts.append(f'  <rect x="{left:.1f}" y="{ry + 8.5:.1f}" width="{w3:.1f}" height="9.0" rx="2.5" fill="{t["lex"]}"/>')
        badge = f"{m3:.0f}×" if m3 >= 20 else f"{m3:.1f}×"
        parts.append(text_el(left + max(w2, w3) + 7, ry + 16.0, badge, size=10.5, fill=t["lex"], weight="700"))
        parts.append(text_el(w - 20, ry + 13.5, f"{before_s} → {after_s}", size=10.0, fill=t["sub"], anchor="end"))
        ry += step

    parts.append(text_el(22, 398, "Note: Log-scale speedup vs initial Core v1 baseline (1×). Wave 2 & current main measured as 3-run medians on identical 2-vCPU KVM.", size=9.8, fill=t["val_muted"]))
    return svg_wrap(w, h, "\n".join(parts), t)


def make_lexfs_io_path_diagram(theme_name: str) -> str:
    """Clean architectural SVG diagram of the LexFS Core v1 Ring-0 + Ring-3 I/O,
    Writeback ZIL, AVX-512 CNSA 2.0 crypto, and 2-barrier TXG pipeline."""
    t = THEMES[theme_name]
    w, h = 920, 496
    is_dark = theme_name == "dark"

    # Soft semantic fills for architecture boxes
    app_bg = "#13233a" if is_dark else "#eff6ff"
    r0_bg  = "#1c1733" if is_dark else "#f5f3ff"
    r3_bg  = "#10281a" if is_dark else "#f0fdf4"
    hw_bg  = "#2a1f0d" if is_dark else "#fffbeb"
    card_bg = "#0d1117" if is_dark else "#ffffff"
    arr_blue = t["lex"]
    arr_green = t["lex_cold"]
    arr_purple = t["peer3"]
    arr_amber = t["peer2"]

    parts = [
        f'  <defs>',
        f'    <marker id="arB" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6.5" markerHeight="6.5" orient="auto-start-reverse"><path d="M 0 1 L 10 5 L 0 9 z" fill="{arr_blue}"/></marker>',
        f'    <marker id="arG" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6.5" markerHeight="6.5" orient="auto-start-reverse"><path d="M 0 1 L 10 5 L 0 9 z" fill="{arr_green}"/></marker>',
        f'    <marker id="arP" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6.5" markerHeight="6.5" orient="auto-start-reverse"><path d="M 0 1 L 10 5 L 0 9 z" fill="{arr_purple}"/></marker>',
        f'    <marker id="arA" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6.5" markerHeight="6.5" orient="auto-start-reverse"><path d="M 0 1 L 10 5 L 0 9 z" fill="{arr_amber}"/></marker>',
        f'  </defs>',
        text_el(w / 2, 30, "LexFS Core v1 — Zero-Lock Read, Writeback ZIL & 2-Barrier CNSA 2.0 Pipeline", size=16.0, fill=t["title"], weight="700", anchor="middle"),
        text_el(w / 2, 48, "Zero filesystem code in Ring 0 · 0-IPC Ring-0 read cache · 4 KiB chained ZIL · 8-way AVX-512 Merkle + AES-256-GCM · Zero-RMW 2 MiB BLK_BATCH", size=11.0, fill=t["sub"], anchor="middle"),

        # Band 1: Applications
        f'  <rect x="24" y="62" width="872" height="72" rx="10" fill="{app_bg}" stroke="{arr_blue}" stroke-width="1.4"/>',
        text_el(40, 81, "APPLICATIONS & SERVICES (UNMODIFIED LINUX ELF + NATIVE LEXELL)", size=10.5, fill=arr_blue, weight="700"),
        f'  <rect x="40" y="90" width="268" height="34" rx="6" fill="{card_bg}" stroke="{arr_blue}" stroke-width="1"/>',
        text_el(174, 111, "POSIX read() / pread() / mmap SHARE_RO", size=11.2, fill=t["title"], weight="600", anchor="middle"),
        f'  <rect x="326" y="90" width="268" height="34" rx="6" fill="{card_bg}" stroke="{arr_blue}" stroke-width="1"/>',
        text_el(460, 111, "write() / fsync() / fdatasync() / open_by_handle", size=11.2, fill=t["title"], weight="600", anchor="middle"),
        f'  <rect x="612" y="90" width="268" height="34" rx="6" fill="{card_bg}" stroke="{arr_blue}" stroke-width="1"/>',
        text_el(746, 111, "LexDB raw-volume (Direct LexRing DMA)", size=11.2, fill=t["title"], weight="600", anchor="middle"),

        # Arrows Band 1 <-> Band 2 (cleanly in inter-band gutter — zero text crossing!)
        f'  <line x1="174" y1="138" x2="174" y2="159" stroke="{arr_blue}" stroke-width="2" marker-end="url(#arB)" marker-start="url(#arB)"/>',
        text_el(184, 152, "0.7 µs hit (0 IPC)", size=9.8, fill=arr_blue, weight="700"),
        f'  <line x1="460" y1="136" x2="460" y2="159" stroke="{arr_purple}" stroke-width="2" marker-end="url(#arP)"/>',
        text_el(470, 152, "SHM v6 syscall", size=9.8, fill=arr_purple, weight="700"),
        f'  <line x1="746" y1="136" x2="746" y2="159" stroke="{arr_amber}" stroke-width="2" marker-end="url(#arA)"/>',
        text_el(756, 152, "Direct DMA", size=9.8, fill=arr_amber, weight="700"),

        # Band 2: Ring-0 LexKernel
        f'  <rect x="24" y="162" width="872" height="86" rx="10" fill="{r0_bg}" stroke="{arr_purple}" stroke-width="1.4"/>',
        text_el(40, 181, "LEXKERNEL RING 0 (0 LOCKS · 0 FILESYSTEM PARSERS · orgId / teamId IN ServiceCtx)", size=10.5, fill=arr_purple, weight="700"),
        f'  <rect x="40" y="190" width="268" height="48" rx="7" fill="{card_bg}" stroke="{arr_purple}" stroke-width="1"/>',
        text_el(174, 210, "CoreLexFsCache (O_RDONLY & O_RDWR)", size=11.3, fill=t["title"], weight="700", anchor="middle"),
        text_el(174, 227, "0-IPC reads · copyPhysPagesToUser · 11.7 GB/s", size=9.8, fill=t["sub"], anchor="middle"),

        f'  <rect x="326" y="190" width="268" height="48" rx="7" fill="{card_bg}" stroke="{arr_purple}" stroke-width="1"/>',
        text_el(460, 210, "LexFS SHM v6 (128-bit FileHandle)", size=11.3, fill=t["title"], weight="700", anchor="middle"),
        text_el(460, 227, "2 MiB bulk slots · mount_generation fencing", size=9.8, fill=t["sub"], anchor="middle"),

        f'  <rect x="612" y="190" width="268" height="48" rx="7" fill="{card_bg}" stroke="{arr_purple}" stroke-width="1"/>',
        text_el(746, 210, "SYS_LEXELL_BLK_BATCH + WLM Queue", size=11.3, fill=t["title"], weight="700", anchor="middle"),
        text_el(746, 227, "512-page (2 MiB) single kick · 25% SLA slots", size=9.8, fill=t["sub"], anchor="middle"),

        # Arrows Band 2 <-> Band 3 (cleanly in inter-band gutter)
        f'  <line x1="174" y1="274" x2="174" y2="251" stroke="{arr_green}" stroke-width="2" marker-end="url(#arG)"/>',
        text_el(184, 266, "Pin RO pages", size=9.8, fill=arr_green, weight="700"),
        f'  <line x1="460" y1="250" x2="460" y2="273" stroke="{arr_purple}" stroke-width="2" marker-end="url(#arP)"/>',
        text_el(470, 266, "SHM miss / write", size=9.8, fill=arr_purple, weight="700"),
        f'  <line x1="746" y1="274" x2="746" y2="251" stroke="{arr_green}" stroke-width="2" marker-end="url(#arG)"/>',
        text_el(756, 266, "2 MiB BLK_BATCH", size=9.8, fill=arr_green, weight="700"),

        # Band 3: Ring-3 lexfsd_native
        f'  <rect x="24" y="276" width="872" height="114" rx="10" fill="{r3_bg}" stroke="{arr_green}" stroke-width="1.4"/>',
        text_el(40, 295, "RING-3 lexfsd_native SHARD (LOCK-FREE CO-W + CRYPTO WORKER CELL · 13.9K PURE-LEXELL LOC)", size=10.5, fill=arr_green, weight="700"),

        f'  <rect x="40" y="305" width="268" height="74" rx="7" fill="{card_bg}" stroke="{arr_green}" stroke-width="1"/>',
        text_el(174, 324, "32 MiB Writeback PageCache & Slabs", size=11.5, fill=t["title"], weight="700", anchor="middle"),
        text_el(174, 341, "• Direct SHM → PageCache + async stream seal", size=9.8, fill=t["sub"], anchor="middle"),
        text_el(174, 356, "• Scoped (orgId/_system, SHA-384) SHARE_RO", size=9.8, fill=t["sub"], anchor="middle"),
        text_el(174, 371, "• Cached getdents64 dir slab (10.2 µs readdir)", size=9.8, fill=t["sub"], anchor="middle"),

        f'  <rect x="326" y="305" width="268" height="74" rx="7" fill="{card_bg}" stroke="{arr_green}" stroke-width="1"/>',
        text_el(460, 324, "TXG-Batched CoW B+tree & Chained ZIL", size=11.5, fill=t["title"], weight="700", anchor="middle"),
        text_el(460, 341, "• fsync fast path: 4K ZIL + 1 fdatasync (675 µs)", size=9.8, fill=t["sub"], anchor="middle"),
        text_el(460, 356, "• Bulk sorted extent upsert (128-item leaves)", size=9.8, fill=t["sub"], anchor="middle"),
        text_el(460, 371, "• O(1) multi-zone alloc + 5% delete slack", size=9.8, fill=t["sub"], anchor="middle"),

        f'  <rect x="612" y="305" width="268" height="74" rx="7" fill="{card_bg}" stroke="{arr_green}" stroke-width="1"/>',
        text_el(746, 324, "2-vCPU Crypto Worker Cell & Flusher", size=11.5, fill=t["title"], weight="700", anchor="middle"),
        text_el(746, 341, "• 2-core VAES512 AES-GCM + 8-way SHA-384", size=9.8, fill=t["sub"], anchor="middle"),
        text_el(746, 356, "• Zero-copy ArenaBuf + overlapped BLK_BATCH", size=9.8, fill=t["sub"], anchor="middle"),
        text_el(746, 371, "• ML-DSA-87 hidden behind Barrier 1 (~0 µs wait)", size=9.8, fill=t["sub"], anchor="middle"),

        # Arrow Band 3 -> Band 4 (cleanly in inter-band gutter)
        f'  <line x1="746" y1="392" x2="746" y2="412" stroke="{arr_amber}" stroke-width="2" marker-end="url(#arA)"/>',
        text_el(734, 406, "Barrier 1 (DATA+META+ZM) → Barrier 2 (Uberblock) → Whole-Zone TRIM", size=9.8, fill=arr_amber, weight="700", anchor="end"),

        # Band 4: On-Disk Storage Layout
        f'  <rect x="24" y="415" width="872" height="68" rx="10" fill="{hw_bg}" stroke="{arr_amber}" stroke-width="1.4"/>',
        text_el(40, 434, "NVMe / VIRTIO-BLK STORAGE (STRICT 2-BARRIER CoW DURABILITY · ZERO IN-PLACE OVERWRITE)", size=10.5, fill=arr_amber, weight="700"),

        f'  <rect x="40" y="442" width="204" height="32" rx="6" fill="{card_bg}" stroke="{arr_amber}" stroke-width="1"/>',
        text_el(142, 462, "DATA Zones (4K–64K Slabs)", size=10.8, fill=t["title"], weight="600", anchor="middle"),
        f'  <rect x="258" y="442" width="194" height="32" rx="6" fill="{card_bg}" stroke="{arr_amber}" stroke-width="1"/>',
        text_el(355, 462, "META Zones (64 KiB Slabs)", size=10.8, fill=t["title"], weight="600", anchor="middle"),
        f'  <rect x="466" y="442" width="196" height="32" rx="6" fill="{card_bg}" stroke="{arr_amber}" stroke-width="1"/>',
        text_el(564, 462, "ZIL Zones (4K Chained Log)", size=10.8, fill=t["title"], weight="600", anchor="middle"),
        f'  <rect x="676" y="442" width="204" height="32" rx="6" fill="{card_bg}" stroke="{arr_amber}" stroke-width="1"/>',
        text_el(778, 462, "4-Slot ML-DSA-87 Uberblocks", size=10.8, fill=t["title"], weight="600", anchor="middle"),
    ]
    return svg_wrap(w, h, "\n".join(parts), t)


GENERATORS = {
    "lexell-http": make_http_chart,
    "lexell-compile": make_compile_chart,
    "lexell-micro": make_lexell_micro_chart,
    "lexell-micro-java": make_lexell_micro_java_chart,
    "lexell-simd": make_lexell_simd_chart,
    "lexell-regex": make_lexell_regex_chart,
    "lexell-json": make_lexell_json_chart,
    "lexell-xml": make_lexell_xml_chart,
    "lexell-decimal": make_lexell_decimal_chart,
    "lexell-commands": make_lexell_commands_chart,
    "lexell-cells-bench": make_lexell_cells_chart,
    "lexdb-summary": make_lexdb_summary_chart,
    "lexdb-olap": make_lexdb_olap_chart,
    "lexdb-jsonbench": make_lexdb_jsonbench_chart,
    "lexdb-jsonout": make_lexdb_jsonout_chart,
    "lexdb-oltp": make_lexdb_oltp_chart,
    "lexdb-graph": make_lexdb_graph_chart,
    "lexdb-mv-skip": make_lexdb_mv_skip_chart,
    "lexdb-match-recognize": make_lexdb_match_recognize_chart,
    "lexdb-compression": make_lexdb_compression_chart,
    "lxa-summary": make_lxa_summary_chart,
    "lexjs-size": make_lexjs_size_chart,
    "lexjs-bench": make_lexjs_bench_chart,
    "lexfs-bench": make_lexfs_bench_chart,
    "lexfs-progression": make_lexfs_progression_chart,
    "lexfs-io-path": make_lexfs_io_path_diagram,
}


def main():
    import sys
    wanted = set(sys.argv[1:]) if len(sys.argv) > 1 else set(GENERATORS.keys())
    for name, fn in GENERATORS.items():
        if name not in wanted:
            continue
        for theme in ("light", "dark"):
            out = OUT_DIR / f"{name}-{theme}.svg"
            out.write_text(fn(theme), encoding="utf-8")
            print(f"wrote {out.name} ({out.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
