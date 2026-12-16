#!/usr/bin/env python3
"""Deterministic QOI wallpaper generator for LexDesk themes.

Generates two crisp, minimalist precision-instrument / geometric topographic
QOI wallpapers (1-default.qoi and 2-alt.qoi) for every built-in LexDesk theme.
Pure Python stdlib (no Pillow/numpy required) so LexOS image builds stay
100% reproducible and fast.
"""

from __future__ import annotations

import argparse
import math
from pathlib import Path
import struct

# (slug, bg_darker, bg, bg_lighter, accent, accent2, is_dark)
THEMES = [
    ("tokyo-night",      0x13141c, 0x1a1b26, 0x24283b, 0x7aa2f7, 0xbb9af7, True),
    ("catppuccin",       0x11111b, 0x1e1e2e, 0x313244, 0x89b4fa, 0xcba6f7, True),
    ("catppuccin-latte", 0xdce0e8, 0xeff1f5, 0xffffff, 0x1e66f5, 0x8839ef, False),
    ("rose-pine",        0x13111c, 0x191724, 0x26233a, 0xebbcba, 0xc4a7e7, True),
    ("gruvbox",          0x1d2021, 0x282828, 0x3c3836, 0xfabd2f, 0xfe8019, True),
    ("everforest",       0x232a2e, 0x2d353b, 0x3d484d, 0xa7c080, 0x83c092, True),
    ("nord",             0x242933, 0x2e3440, 0x3b4252, 0x88c0d0, 0x81a1c1, True),
    ("matte-black",      0x0a0a0a, 0x121212, 0x242424, 0xe68e0d, 0xf5c211, True),
    ("flexoki-light",    0xe6e4d9, 0xfffcf0, 0xf2f0e5, 0x205ea6, 0x24837b, False),
]


def unpack_rgb(c: int) -> tuple[int, int, int]:
    return ((c >> 16) & 255, (c >> 8) & 255, c & 255)


def mix(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    t = max(0.0, min(1.0, t))
    it = 1.0 - t
    return (
        int(a[0] * it + b[0] * t + 0.5) & 255,
        int(a[1] * it + b[1] * t + 0.5) & 255,
        int(a[2] * it + b[2] * t + 0.5) & 255,
    )


def encode_qoi_rgb(w: int, h: int, rows: list[list[tuple[int, int, int]]]) -> bytes:
    """Fast pure-Python QOI RGB encoder (valid QOI v1, channels=3, sRGB)."""
    out = bytearray()
    out.extend(b"qoif")
    out.extend(struct.pack(">IIBB", w, h, 3, 0))
    index = [(0, 0, 0, 0)] * 64
    pr, pg, pb = 0, 0, 0
    run = 0
    for row in rows:
        for r, g, b in row:
            if r == pr and g == pg and b == pb:
                run += 1
                if run == 62:
                    out.append(0xC0 | (run - 1))
                    run = 0
                continue
            if run > 0:
                out.append(0xC0 | (run - 1))
                run = 0
            idx = (r * 3 + g * 5 + b * 7 + 255 * 11) & 63
            px = (r, g, b, 255)
            if index[idx] == px:
                out.append(idx)
            else:
                index[idx] = px
                dr = ((r - pr + 128) & 255) - 128
                dg = ((g - pg + 128) & 255) - 128
                db = ((b - pb + 128) & 255) - 128
                if -2 <= dr <= 1 and -2 <= dg <= 1 and -2 <= db <= 1:
                    out.append(0x40 | ((dr + 2) << 4) | ((dg + 2) << 2) | (db + 2))
                else:
                    dr_dg = dr - dg
                    db_dg = db - dg
                    if -32 <= dg <= 31 and -8 <= dr_dg <= 7 and -8 <= db_dg <= 7:
                        out.append(0x80 | (dg + 32))
                        out.append(((dr_dg + 8) << 4) | (db_dg + 8))
                    else:
                        out.append(0xFE)
                        out.append(r)
                        out.append(g)
                        out.append(b)
            pr, pg, pb = r, g, b
    if run > 0:
        out.append(0xC0 | (run - 1))
    out.extend(b"\x00\x00\x00\x00\x00\x00\x00\x01")
    return bytes(out)


def render_topographic(w: int, h: int, bg_darker: int, bg: int, bg_lighter: int,
                       accent: int, accent2: int, is_dark: bool) -> bytes:
    """Variant 1: minimalist stepped topographic horizon ridges + subtle precision ticks."""
    c_dark = unpack_rgb(bg_darker)
    c_bg = unpack_rgb(bg)
    c_hi = unpack_rgb(bg_lighter)
    c_acc = unpack_rgb(accent)
    c_acc2 = unpack_rgb(accent2)

    # 6 clean palette tones (quantized bands keep QOI ~25-45 KiB and razor-crisp).
    sky_top = mix(c_dark, c_bg, 0.35)
    sky_mid = c_bg
    sky_low = mix(c_bg, c_hi, 0.45 if is_dark else 0.55)
    ridge1 = mix(c_bg, c_acc, 0.14 if is_dark else 0.11)
    ridge2 = mix(c_bg, c_acc2, 0.18 if is_dark else 0.14)
    ridge3 = mix(c_dark, c_acc, 0.22 if is_dark else 0.18)
    line_acc = mix(c_bg, c_acc, 0.48 if is_dark else 0.38)
    line_acc2 = mix(c_bg, c_acc2, 0.42 if is_dark else 0.34)
    grid_dot = mix(c_bg, c_hi, 0.65 if is_dark else 0.70)

    # Precompute 3 smooth topographic ridge profiles across X.
    r1_y = [0] * w
    r2_y = [0] * w
    r3_y = [0] * w
    for x in range(w):
        nx = x / float(w)
        r1_y[x] = int(h * (0.48 + 0.07 * math.sin(nx * math.tau * 1.15 + 0.4)
                           + 0.03 * math.cos(nx * math.tau * 2.7)))
        r2_y[x] = int(h * (0.63 + 0.06 * math.sin(nx * math.tau * 1.65 + 2.1)
                           + 0.025 * math.sin(nx * math.tau * 3.4 + 0.7)))
        r3_y[x] = int(h * (0.78 + 0.05 * math.cos(nx * math.tau * 1.3 + 1.2)
                           + 0.02 * math.sin(nx * math.tau * 4.1)))

    band1 = int(h * 0.22)
    band2 = int(h * 0.44)
    rows: list[list[tuple[int, int, int]]] = []
    for y in range(h):
        base_sky = sky_top if y < band1 else (sky_mid if y < band2 else sky_low)
        row: list[tuple[int, int, int]] = [base_sky] * w
        on_grid_y = (y % 64) == 32
        for x in range(w):
            y1 = r1_y[x]
            y2 = r2_y[x]
            y3 = r3_y[x]
            if y >= y3:
                row[x] = line_acc if (y - y3) < 2 else ridge3
            elif y >= y2:
                row[x] = line_acc2 if (y - y2) < 2 else ridge2
            elif y >= y1:
                row[x] = line_acc if (y - y1) < 2 else ridge1
            elif on_grid_y and (x % 64) == 32:
                row[x] = grid_dot
        rows.append(row)

    # Subtle instrument crosshairs near corners (inside wallpaper margins).
    for cx, cy in ((96, 112), (w - 96, 112)):
        if 0 <= cx < w and 0 <= cy < h:
            for d in range(-8, 9):
                if 0 <= cx + d < w:
                    rows[cy][cx + d] = line_acc2
                if 0 <= cy + d < h:
                    rows[cy + d][cx] = line_acc2

    return encode_qoi_rgb(w, h, rows)


def render_precision_grid(w: int, h: int, bg_darker: int, bg: int, bg_lighter: int,
                          accent: int, accent2: int, is_dark: bool) -> bytes:
    """Variant 2: architectural precision grid + concentric telemetry rings."""
    c_dark = unpack_rgb(bg_darker)
    c_bg = unpack_rgb(bg)
    c_hi = unpack_rgb(bg_lighter)
    c_acc = unpack_rgb(accent)
    c_acc2 = unpack_rgb(accent2)

    field = mix(c_dark, c_bg, 0.55)
    band_alt = c_bg
    grid_col = mix(c_bg, c_hi, 0.45 if is_dark else 0.65)
    ring1_col = mix(c_bg, c_acc, 0.52 if is_dark else 0.40)
    ring2_col = mix(c_bg, c_acc2, 0.44 if is_dark else 0.34)
    diag_col = mix(c_bg, c_acc, 0.22 if is_dark else 0.16)

    cx = int(w * 0.68)
    cy = int(h * 0.52)
    radii = (110, 190, 270, 350)

    rows: list[list[tuple[int, int, int]]] = []
    for y in range(h):
        is_hline = (y % 80) == 0
        row_base = band_alt if ((y // 160) & 1) == 0 else field
        row: list[tuple[int, int, int]] = [grid_col if is_hline else row_base] * w
        dy = y - cy
        dy2 = dy * dy
        if not is_hline:
            for x in range(0, w, 80):
                row[x] = grid_col
        # Subtle 45-degree telemetry sweep band
        diag_x = int(y * 1.25) + int(w * 0.12)
        for dx_off in range(0, 3):
            xx = diag_x + dx_off
            if 0 <= xx < w:
                row[xx] = diag_col
        # Concentric rings around (cx, cy)
        for idx_r, rad in enumerate(radii):
            r_in2 = (rad - 1) * (rad - 1)
            r_out2 = (rad + 1) * (rad + 1)
            if dy2 <= r_out2:
                col = ring1_col if (idx_r & 1) == 0 else ring2_col
                max_dx = int(math.isqrt(r_out2 - dy2))
                min_dx = int(math.isqrt(max(0, r_in2 - dy2)))
                for side in (-1, 1):
                    for d in range(min_dx, max_dx + 1):
                        xx = cx + side * d
                        if 0 <= xx < w:
                            row[xx] = col
        rows.append(row)

    return encode_qoi_rgb(w, h, rows)


def main() -> int:
    ap = argparse.ArgumentParser(description="Generate LexDesk QOI theme wallpapers.")
    ap.add_argument("--out", required=True, help="Output directory (e.g. .../usr/share/lexdesk/backgrounds)")
    ap.add_argument("--width", type=int, default=1280)
    ap.add_argument("--height", type=int, default=800)
    args = ap.parse_args()

    out_root = Path(args.out)
    total_bytes = 0
    count = 0
    for slug, bg_darker, bg, bg_lighter, accent, accent2, is_dark in THEMES:
        tdir = out_root / slug
        tdir.mkdir(parents=True, exist_ok=True)
        w1 = render_topographic(args.width, args.height, bg_darker, bg, bg_lighter, accent, accent2, is_dark)
        w2 = render_precision_grid(args.width, args.height, bg_darker, bg, bg_lighter, accent, accent2, is_dark)
        p1 = tdir / "1-default.qoi"
        p2 = tdir / "2-alt.qoi"
        p1.write_bytes(w1)
        p2.write_bytes(w2)
        total_bytes += len(w1) + len(w2)
        count += 2
    print(f"[lexdesk-wallpapers] generated {count} QOI wallpapers ({total_bytes // 1024} KiB total) in {out_root}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
