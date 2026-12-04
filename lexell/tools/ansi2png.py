#!/usr/bin/env python3
"""ansi2png: a screen captured with colours (tmux capture-pane -e, the .ans
files of tools/tuidrive.py) as an HTML page and a PNG screenshot of it, to
look at what a terminal program drew (design/lxa.md 7.10, layer 3).
Standard library only; run with python3 -I. Needs chromium for the PNG.

    python3 -I lexell/tools/ansi2png.py SCREEN.ans [OUT.png] [--html-only] [--fg #rrggbb] [--bg #rrggbb]

The page lays out every cell on an exact grid: text in 'JetBrainsMono Nerd
Font' at 16px, one row 20px high, a wide character two cells. The default
colours stand for the terminal's own (a dark background). Without OUT the
PNG goes next to the .ans file.
"""

import html
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unicodedata

FONT_PX = 16
CELL_W = 9.6          # JetBrains Mono's advance is 0.6 em
ROW_H = 20
PAD = 8

BASE16 = ["#15161e", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#a9b1d6",
          "#414868", "#ff899d", "#9fe044", "#faba4a", "#8db0ff", "#c7a9ff", "#a4daff", "#c0caf5"]


def xterm256(n):
    if n < 16:
        return BASE16[n]
    if n < 232:
        n -= 16
        steps = [0, 95, 135, 175, 215, 255]
        return "#%02x%02x%02x" % (steps[n // 36], steps[(n // 6) % 6], steps[n % 6])
    v = 8 + (n - 232) * 10
    return "#%02x%02x%02x" % (v, v, v)


def cell_width(ch):
    if not ch:
        return 0
    o = ord(ch[0])
    if unicodedata.combining(ch[0]):
        return 0
    if unicodedata.east_asian_width(ch[0]) in ("W", "F") or 0x1F300 <= o <= 0x1FAFF:
        return 2
    return 1


class Pen:
    def __init__(self):
        self.reset()

    def reset(self):
        self.fg = None
        self.bg = None
        self.bold = self.dim = self.italic = self.under = self.reverse = False

    def key(self):
        return (self.fg, self.bg, self.bold, self.dim, self.italic, self.under, self.reverse)

    def sgr(self, params):
        ps = [int(p) if p else 0 for p in params.split(";")] if params else [0]
        i = 0
        while i < len(ps):
            p = ps[i]
            if p == 0:
                self.reset()
            elif p == 1:
                self.bold = True
            elif p == 2:
                self.dim = True
            elif p == 3:
                self.italic = True
            elif p == 4:
                self.under = True
            elif p == 7:
                self.reverse = True
            elif p == 22:
                self.bold = self.dim = False
            elif p == 23:
                self.italic = False
            elif p == 24:
                self.under = False
            elif p == 27:
                self.reverse = False
            elif 30 <= p <= 37:
                self.fg = BASE16[p - 30]
            elif 90 <= p <= 97:
                self.fg = BASE16[p - 90 + 8]
            elif 40 <= p <= 47:
                self.bg = BASE16[p - 40]
            elif 100 <= p <= 107:
                self.bg = BASE16[p - 100 + 8]
            elif p == 39:
                self.fg = None
            elif p == 49:
                self.bg = None
            elif p in (38, 48) and i + 1 < len(ps):
                if ps[i + 1] == 2 and i + 4 < len(ps):
                    c = "#%02x%02x%02x" % (ps[i + 2], ps[i + 3], ps[i + 4])
                    i += 4
                elif ps[i + 1] == 5 and i + 2 < len(ps):
                    c = xterm256(ps[i + 2])
                    i += 2
                else:
                    c = None
                if p == 38:
                    self.fg = c
                else:
                    self.bg = c
            i += 1


def parse(text):
    """Rows of cells: (grapheme, style key); a wide cell is followed by None."""
    rows = []
    pen = Pen()
    for line in text.split("\n"):
        cells = []
        i = 0
        while i < len(line):
            c = line[i]
            if c == "\x1b":
                m = re.match(r"\x1b\[([0-9;:]*)m", line[i:])
                if m:
                    pen.sgr(m.group(1).replace(":", ";"))
                    i += m.end()
                    continue
                m = re.match(r"\x1b(\[[0-9;?]*[A-Za-z]|\][^\x07\x1b]*(\x07|\x1b\\))", line[i:])
                i += m.end() if m else 1
                continue
            g = c
            i += 1
            while i < len(line) and (unicodedata.combining(line[i]) or line[i] in "‍️" or
                                     (g and g[-1] == "‍")):
                g += line[i]
                i += 1
            w = cell_width(g)
            if w == 0 and cells:
                prev = cells[-1]
                cells[-1] = (prev[0] + g, prev[1])
                continue
            cells.append((g, pen.key()))
            if w == 2:
                cells.append((None, pen.key()))
        rows.append(cells)
    while rows and not rows[-1]:
        rows.pop()
    return rows


def to_html(rows, fg, bg):
    cols = max((len(r) for r in rows), default=0)
    out = []
    out.append("<!DOCTYPE html><html><head><meta charset='utf-8'><style>")
    out.append("html,body{margin:0;padding:0;background:%s}" % bg)
    out.append(".s{padding:%dpx;font-family:'JetBrainsMono Nerd Font','JetBrains Mono',monospace;font-size:%dpx;"
               "line-height:%dpx;color:%s;white-space:pre}" % (PAD, FONT_PX, ROW_H, fg))
    out.append(".r{height:%dpx;width:%.1fpx;overflow:hidden;white-space:pre}" % (ROW_H, cols * CELL_W))
    out.append(".c{display:inline-block;height:%dpx;vertical-align:top;overflow:visible}" % ROW_H)
    out.append("</style></head><body><div class='s'>")
    for r in rows:
        out.append("<div class='r'>")
        j = 0
        while j < len(r):
            g, k = r[j]
            if g is None:
                j += 1
                continue
            # A run of one style, cell by cell (each cell its own width keeps the grid exact).
            style = css(k, fg, bg)
            out.append("<span style='%s'>" % style)
            while j < len(r) and r[j][1] == k:
                g = r[j][0]
                if g is None:
                    j += 1
                    continue
                w = 2 if j + 1 < len(r) and r[j + 1][0] is None else 1
                out.append("<span class='c' style='width:%.1fpx'>%s</span>" % (w * CELL_W, html.escape(g)))
                j += 1
            out.append("</span>")
        out.append("</div>")
    out.append("</div></body></html>")
    return "".join(out), cols


def css(k, deffg, defbg):
    fg, bg, bold, dim, italic, under, reverse = k
    f = fg or deffg
    b = bg or defbg
    if reverse:
        f, b = b, f
    s = "color:%s;" % f
    if b != defbg or reverse:
        s += "background:%s;" % b
    if bold:
        s += "font-weight:bold;"
    if dim:
        s += "opacity:0.6;"
    if italic:
        s += "font-style:italic;"
    if under:
        s += "text-decoration:underline;"
    return s


def main():
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print(__doc__)
        return 2
    src = args[0]
    png = None
    html_only = False
    fg, bg = "#c0caf5", "#1a1b26"
    i = 1
    while i < len(args):
        if args[i] == "--html-only":
            html_only = True
        elif args[i] == "--fg":
            fg = args[i + 1]
            i += 1
        elif args[i] == "--bg":
            bg = args[i + 1]
            i += 1
        else:
            png = args[i]
        i += 1
    if png is None:
        png = os.path.splitext(src)[0] + ".png"
    with open(src, encoding="utf-8", errors="replace") as f:
        rows = parse(f.read())
    page, cols = to_html(rows, fg, bg)
    htmlpath = os.path.splitext(png)[0] + ".html"
    with open(htmlpath, "w", encoding="utf-8") as f:
        f.write(page)
    if html_only:
        print(htmlpath)
        return 0
    chrome = shutil.which("chromium") or shutil.which("chromium-browser") or shutil.which("google-chrome")
    if not chrome:
        print("ansi2png: no chromium; wrote " + htmlpath, file=sys.stderr)
        return 1
    w = int(cols * CELL_W + 2 * PAD + 0.999)
    h = len(rows) * ROW_H + 2 * PAD
    profile = tempfile.mkdtemp(prefix="ansi2png-")
    try:
        r = subprocess.run([chrome, "--headless=new", "--disable-gpu", "--no-sandbox", "--hide-scrollbars",
                            "--user-data-dir=" + profile, "--window-size=%d,%d" % (w, h),
                            "--screenshot=" + os.path.abspath(png), "file://" + os.path.abspath(htmlpath)],
                           capture_output=True, timeout=60)
    finally:
        shutil.rmtree(profile, ignore_errors=True)
    if r.returncode != 0 or not os.path.exists(png):
        print("ansi2png: chromium failed: " + r.stderr.decode(errors="replace")[-500:], file=sys.stderr)
        return 1
    print(png)
    return 0


if __name__ == "__main__":
    sys.exit(main())
