#!/usr/bin/env python3
"""
Build the full LexView-powered lexell.net static site from top-level Markdown docs.

Usage:
  python3 lexview/tools/build_lexell_lexview_site.py --src /path/to/lexell --out /path/to/out
"""

from __future__ import annotations

import argparse
import html
import json
import math
import os
import posixpath
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

DOCS = [
    ("overview", "README.md", "Lexell Overview", "OVERVIEW"),
    ("taskman", "TASKMAN.md", "Taskman", "APPS & TOOLS"),
    ("lxa", "LXA.md", "LXA Coding Agent", "APPS & TOOLS"),
    ("lexterm", "LEXTERM.md", "LexTerm", "APPS & TOOLS"),
    ("sqlsh", "SQLSH.md", "sqlsh", "APPS & TOOLS"),
    ("lexview", "LEXVIEW.md", "LexView", "WEB & UI"),
    ("lexweb", "LEXWEB.md", "LexWeb", "WEB & UI"),
    ("lexjs", "LEXJS.md", "LexJS", "WEB & UI"),
    ("lexui", "LEXUI.md", "LexUI", "WEB & UI"),
    ("lexdb", "LEXDB.md", "LexDB", "SYSTEMS"),
    ("lexkernel", "LEXKERNEL.md", "LexKernel", "SYSTEMS"),
    ("lexdesk", "LEXDESK.md", "LexDesk", "SYSTEMS"),
    ("lexplex", "LEXPLEX.md", "LexPlex", "SYSTEMS"),
    ("performance", "PERFORMANCE.md", "Benchmarks & Performance", "ARCHITECTURE & BENCHMARKS"),
    ("rethinking-the-web", "lexview/docs/rethinking-the-web/rethinking-the-web.md", "Rethinking the Web", "ARCHITECTURE & BENCHMARKS"),
    ("core-principles", "lexview/docs/rethinking-the-web/core-principles.md", "Core Principles & Red Lines", "ARCHITECTURE & BENCHMARKS"),
]

NAV_LABELS = {
    "performance": "Benchmarks",
    "core-principles": "Core Principles",
}

LIVE_DEMOS = [
    ("demo-mail", "Mail Workspace", "3-Pane"),
    ("demo-cap", "CAP Sandbox", ".lexw"),
    ("demo-playground", "Playground", "Live"),
]

GITHUB_BLOB_BASE = "https://github.com/busterwood/lexell/blob/main/"


def inspect_image_dims(path: Path) -> tuple[int, int]:
    """Return exact (width, height) from PNG IHDR, SVG viewBox/attrs, JPEG SOF, or fallback 1600x1000."""
    suffix = path.suffix.lower()
    try:
        if suffix == ".png":
            with path.open("rb") as f:
                hdr = f.read(24)
            if len(hdr) >= 24 and hdr[:8] == b"\x89PNG\r\n\x1a\n":
                w, h = struct.unpack(">II", hdr[16:24])
                if w > 0 and h > 0:
                    return int(w), int(h)
        elif suffix == ".svg":
            head = path.read_text(encoding="utf-8", errors="ignore")[:2048]
            m_vb = re.search(r'viewBox\s*=\s*["\']\s*[-0-9.]+\s+[-0-9.]+\s+([0-9.]+)\s+([0-9.]+)\s*["\']', head)
            if m_vb:
                w = max(1, int(round(float(m_vb.group(1)))))
                h = max(1, int(round(float(m_vb.group(2)))))
                return w, h
            m_w = re.search(r'\bwidth\s*=\s*["\']([0-9.]+)', head)
            m_h = re.search(r'\bheight\s*=\s*["\']([0-9.]+)', head)
            if m_w and m_h:
                w = max(1, int(round(float(m_w.group(1)))))
                h = max(1, int(round(float(m_h.group(1)))))
                return w, h
    except Exception:
        pass
    return 1600, 1000


def sanitize_alt(alt: str) -> str:
    clean = " ".join(html.unescape(alt or "").split())
    clean = clean.replace('"', "'").replace("[", "(").replace("]", ")")
    return clean[:120]


def xml_esc(s: str) -> str:
    return (
        s.replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace('"', "&quot;")
    )


def split_code_fences(text: str) -> list[tuple[bool, str]]:
    """Split markdown into (is_code_fence, chunk) segments so code blocks are never altered."""
    lines = text.splitlines(keepends=True)
    segments: list[tuple[bool, str]] = []
    buf: list[str] = []
    in_fence = False
    fence_char = ""
    fence_len = 0

    for line in lines:
        stripped = line.lstrip()
        m = re.match(r'^(`{3,}|~{3,})', stripped)
        if not in_fence:
            if m:
                if buf:
                    segments.append((False, "".join(buf)))
                    buf = []
                in_fence = True
                fence_char = m.group(1)[0]
                fence_len = len(m.group(1))
                buf.append(line)
            else:
                buf.append(line)
        else:
            buf.append(line)
            if stripped.startswith(fence_char * fence_len) and stripped.strip(fence_char + " \t\r\n") == "":
                segments.append((True, "".join(buf)))
                buf = []
                in_fence = False

    if buf:
        segments.append((in_fence, "".join(buf)))
    return segments


class AssetManager:
    def __init__(self, src_root: Path, out_media: Path):
        self.src_root = src_root.resolve()
        self.out_media = out_media
        self.copied: dict[str, tuple[str, int, int]] = {}  # repo_rel -> (web_rel, w, h)

    def register(self, doc_dir: Path, raw_ref: str) -> tuple[str, int, int] | None:
        ref = raw_ref.strip().split("?")[0].split("#")[0]
        if not ref or ref.startswith(("http://", "https://", "data:")):
            return None
        cand = (doc_dir / ref).resolve()
        if not cand.exists() or not cand.is_file():
            # Try from repo root
            cand2 = (self.src_root / ref.lstrip("/")).resolve()
            if cand2.exists() and cand2.is_file():
                cand = cand2
            else:
                return None
        try:
            repo_rel = cand.relative_to(self.src_root).as_posix()
        except ValueError:
            repo_rel = cand.name

        if repo_rel in self.copied:
            return self.copied[repo_rel]

        # Keep clean short media paths under ./media/
        short_rel = repo_rel
        for prefix in ("lexell/docs/", "lexview/docs/rethinking-the-web/", "lexview/docs/"):
            if short_rel.startswith(prefix):
                short_rel = short_rel[len(prefix):]
                break

        dst = self.out_media / short_rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(cand, dst)
        w, h = inspect_image_dims(cand)
        web_rel = f"./media/{short_rel}"
        self.copied[repo_rel] = (web_rel, w, h)
        return self.copied[repo_rel]


def make_image_directive(
    w: int,
    h: int,
    url: str,
    dark_url: str | None = None,
    light_url: str | None = None,
    width_hint: int | None = None,
    alt: str = "",
) -> str:
    g = math.gcd(max(1, w), max(1, h))
    aw, ah = max(1, w // g), max(1, h // g)
    if aw > 999 or ah > 999:
        aw, ah = w, h
    attrs = [f"aspect={aw}:{ah}"]
    if dark_url and light_url and dark_url != light_url:
        attrs.append(f"dark={dark_url}")
        attrs.append(f"light={light_url}")
    if width_hint and width_hint > 0:
        attrs.append(f"maxw={min(680, max(220, width_hint))}")
    elif h > w * 1.15:
        attrs.append("maxw=340")
    clean_alt = sanitize_alt(alt)
    if clean_alt:
        attrs.append(f'alt="{clean_alt}"')
    return f"\n\n![image {' '.join(attrs)}]({url})\n\n"


def clean_html_outside_backticks(text: str) -> str:
    """Clean raw HTML tags (<br>, <details>, <summary>, comments, entities) without touching inline `code`."""
    parts = re.split(r"(`[^`\n]+`)", text)
    out: list[str] = []
    for idx, part in enumerate(parts):
        if idx % 2 == 1:
            out.append(part)
            continue
        # Remove HTML comments
        p = re.sub(r"<!--.*?-->", "", part, flags=re.S)
        # Convert <br> inside table rows to space, otherwise newline
        lines_out = []
        for line in p.splitlines(keepends=True):
            if line.lstrip().startswith("|"):
                line = re.sub(r"<br\s*/?>", " ", line, flags=re.I)
            else:
                line = re.sub(r"<br\s*/?>", "\n", line, flags=re.I)
            lines_out.append(line)
        p = "".join(lines_out)
        # Clean <details> / <summary>
        p = re.sub(r"<summary[^>]*>(.*?)</summary>", lambda m: f"\n\n**{m.group(1).strip()}**\n\n", p, flags=re.S | re.I)
        p = re.sub(r"</?(?:details|div|p|center|span|figure|figcaption|sup|sub)\b[^>]*>", "", p, flags=re.I)
        # Clean common HTML entities in prose
        p = (
            p.replace("&mdash;", "—")
            .replace("&ndash;", "–")
            .replace("&nbsp;", " ")
            .replace("&amp;", "&")
            .replace("&quot;", '"')
        )
        out.append(p)
    return "".join(out)


def convert_markdown_to_lexd(
    src_root: Path,
    rel_md: str,
    slug: str,
    title: str,
    category: str,
    doc_map: dict[str, str],
    assets: AssetManager,
) -> tuple[str, list[str], str]:
    """Convert one Markdown document to .lexd and return (lexd_text, headings, summary)."""
    md_path = (src_root / rel_md).resolve()
    doc_dir = md_path.parent
    raw = md_path.read_text(encoding="utf-8")

    # Strip existing YAML frontmatter if present (we emit clean normalized frontmatter)
    if raw.startswith("---\n"):
        end_fm = raw.find("\n---\n", 4)
        if end_fm > 0:
            raw = raw[end_fm + 5:]

    segments = split_code_fences(raw)
    converted_parts: list[str] = []
    headings: list[str] = []
    summary_lines: list[str] = []

    def repl_picture(m: re.Match[str]) -> str:
        block = m.group(0)
        dark_m = re.search(r'prefers-color-scheme:\s*dark[^>]*srcset=["\']([^"\']+)["\']', block, re.I)
        light_m = re.search(r'prefers-color-scheme:\s*light[^>]*srcset=["\']([^"\']+)["\']', block, re.I)
        img_src_m = re.search(r'<img\b[^>]*\bsrc=["\']([^"\']+)["\']', block, re.I)
        alt_m = re.search(r'<img\b[^>]*\balt=["\']([^"\']*)["\']', block, re.I)
        w_m = re.search(r'<img\b[^>]*\bwidth=["\']?(\d+)', block, re.I)

        dark_info = assets.register(doc_dir, dark_m.group(1)) if dark_m else None
        light_info = assets.register(doc_dir, light_m.group(1)) if light_m else None
        fb_info = assets.register(doc_dir, img_src_m.group(1)) if img_src_m else None

        primary = light_info or dark_info or fb_info
        if not primary:
            return ""
        url, w, h = primary
        dark_url = dark_info[0] if dark_info else None
        light_url = light_info[0] if light_info else None
        width_hint = int(w_m.group(1)) if w_m else None
        alt = alt_m.group(1) if alt_m else ""
        return make_image_directive(w, h, url, dark_url=dark_url, light_url=light_url, width_hint=width_hint, alt=alt)

    def repl_img_tag(m: re.Match[str]) -> str:
        tag = m.group(0)
        src_m = re.search(r'\bsrc=["\']([^"\']+)["\']', tag, re.I)
        alt_m = re.search(r'\balt=["\']([^"\']*)["\']', tag, re.I)
        w_m = re.search(r'\bwidth=["\']?(\d+)', tag, re.I)
        if not src_m:
            return ""
        info = assets.register(doc_dir, src_m.group(1))
        if not info:
            return ""
        url, w, h = info
        width_hint = int(w_m.group(1)) if w_m else None
        return make_image_directive(w, h, url, width_hint=width_hint, alt=alt_m.group(1) if alt_m else "")

    def repl_md_img(m: re.Match[str]) -> str:
        alt = m.group(1)
        href = m.group(2).strip().split()[0]
        # Preserve native LexDoc directives if already present
        if alt.startswith(("embed ", "video ", "image ")):
            return m.group(0)
        info = assets.register(doc_dir, href)
        if not info:
            return m.group(0)
        url, w, h = info
        return make_image_directive(w, h, url, alt=alt)

    def repl_link(m: re.Match[str]) -> str:
        label = m.group(1)
        target = m.group(2).strip()
        if not target or target.startswith(("http://", "https://", "mailto:", "#")):
            return m.group(0)
        # Split optional title or fragment
        href_only = target.split()[0]
        if "#" in href_only:
            path_part, frag = href_only.split("#", 1)
            frag_suffix = "#" + frag
        else:
            path_part, frag_suffix = href_only, ""

        if not path_part:
            return m.group(0)

        # Resolve relative to doc_dir
        doc_rel_dir = posixpath.dirname(rel_md)
        norm = posixpath.normpath(posixpath.join(doc_rel_dir, path_part)) if doc_rel_dir else posixpath.normpath(path_part)
        if norm.startswith("./"):
            norm = norm[2:]

        if norm in doc_map:
            return f"[{label}](/docs/{doc_map[norm]}{frag_suffix})"
        # Also match basename for top-level docs
        if path_part in doc_map:
            return f"[{label}](/docs/{doc_map[path_part]}{frag_suffix})"

        # Check if it's a repo-internal file/dir -> rewrite to GitHub
        cand = (src_root / norm).resolve()
        try:
            rel_repo = cand.relative_to(src_root.resolve()).as_posix()
            if cand.exists():
                return f"[{label}]({GITHUB_BLOB_BASE}{rel_repo}{frag_suffix})"
        except ValueError:
            pass
        return f"[{label}]({GITHUB_BLOB_BASE}{norm.lstrip('/')}{frag_suffix})"

    for is_code, chunk in segments:
        if is_code:
            converted_parts.append(chunk)
            continue

        # 1. <picture>...</picture>
        p = re.sub(r"<picture\b[^>]*>.*?</picture>", repl_picture, chunk, flags=re.S | re.I)
        # 2. Standalone <img>
        p = re.sub(r"<img\b[^>]*>", repl_img_tag, p, flags=re.I)
        # 3. Markdown images ![alt](path)
        p = re.sub(r"!\[([^\]]*)\]\(([^)]+)\)", repl_md_img, p)
        # 4. Relative links [label](href) (negative lookbehind for '!')
        p = re.sub(r"(?<!!)\[([^\]]+)\]\(([^)]+)\)", repl_link, p)
        # 5. Clean remaining HTML tags outside backticks
        p = clean_html_outside_backticks(p)

        # Collect headings & summary for search index
        for line in p.splitlines():
            s = line.strip()
            hm = re.match(r"^#{2,4}\s+(.+)$", s)
            if hm:
                h_txt = re.sub(r"[`*_\[\]]", "", hm.group(1)).strip()
                if h_txt and len(headings) < 30:
                    headings.append(h_txt)
            elif (
                len(summary_lines) < 2
                and len(s) > 40
                and not s.startswith(("#", "|", "-", "*", ">", "![", "```"))
            ):
                plain = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", s)
                plain = re.sub(r"[`*_]", "", plain).strip()
                if plain:
                    summary_lines.append(plain)

        converted_parts.append(p)

    body = "".join(converted_parts).strip()
    body = re.sub(r"\n{3,}", "\n\n", body)

    if slug == "taskman":
        video_block = (
            "## Live Video Demos\n\n"
            "Click either poster frame below to mount and play the real H.264 stream (`defer=\"click\"` fetches **0 video bytes** until clicked):\n\n"
            "![video aspect=16:9 defer=click poster=/assets/video/taskman-demo-poster.jpg "
            "title=\"Taskman Full Walkthrough — Live Sparklines, Time-Travel Scrubbing & cgroup v2\"]"
            "(/assets/video/taskman-demo.mp4)\n\n"
            "![video aspect=16:9 defer=click poster=/assets/video/taskman-themes-poster.jpg "
            "title=\"Taskman Theme Tour — 14 Live LexUI Themes (Obsidian, Nordic Paper, Cupertino...)\"]"
            "(/assets/video/taskman-themes.mp4)\n\n"
        )
        if "## Screenshots" in body:
            body = body.replace("## Screenshots", video_block + "## Screenshots", 1)
        else:
            body = body + "\n\n" + video_block.strip()
        if "Live Video Demos" not in headings:
            headings.insert(0, "Live Video Demos")

    src_name = Path(rel_md).name
    frontmatter = (
        "---\n"
        f"title: {title}\n"
        f"category: {category}\n"
        f"source: {rel_md}\n"
        f"tags: [{category.title()}, {src_name}]\n"
        "---\n\n"
    )
    summary = " ".join(summary_lines)[:220]
    return frontmatter + body + "\n", headings, summary


def build_nav_lexsh() -> str:
    lines = ['<Scroll id="nav-scroll" w="grow" h="grow" pad="3" gap="1">']
    groups: list[tuple[str, list[tuple[str, str]]]] = []
    by_cat: dict[str, list[tuple[str, str]]] = {}
    for slug, _rel, title, cat in DOCS:
        if cat not in by_cat:
            by_cat[cat] = []
            groups.append((cat, by_cat[cat]))
        by_cat[cat].append((slug, NAV_LABELS.get(slug, title)))

    for gi, (cat, items) in enumerate(groups):
        if gi > 0:
            lines.append('  <Row pad="2 0" h="fit"><Divider /></Row>')
        lines.append(f'  <Row pad="1 2" h="fit"><Text size="xs" weight="bold" color="text-dim">{xml_esc(cat)}</Text></Row>')
        for slug, label in items:
            lines.append(f'  <Item id="{slug}" pad="1 3" h="fixed(31)">')
            lines.append('    <Row w="grow" align="center" gap="2">')
            lines.append(f'      <Text size="sm">{xml_esc(label)}</Text>')
            lines.append('    </Row>')
            lines.append('  </Item>')

    lines.append('  <Row pad="2 0" h="fit"><Divider /></Row>')
    lines.append('  <Row pad="1 2" h="fit"><Text size="xs" weight="bold" color="text-dim">LIVE DEMOS</Text></Row>')
    for demo_id, label, badge in LIVE_DEMOS:
        lines.append(f'  <Item id="{demo_id}" pad="1 3" h="fixed(31)">')
        lines.append('    <Row w="grow" align="center" gap="2">')
        lines.append(f'      <Text size="sm">{xml_esc(label)}</Text>')
        lines.append('      <Spacer w="grow(1)" />')
        lines.append(f'      <Badge variant="primary" label="{xml_esc(badge)}" />')
        lines.append('    </Row>')
        lines.append('  </Item>')

    lines.append('</Scroll>')
    return "\n".join(lines) + "\n"


def build_site_lexsh() -> str:
    quick_items = []
    for slug, _rel, title, cat in DOCS[:6]:
        quick_items.append(
            f'        <Item id="{slug}" pad="2 3">\n'
            f'          <Col gap="1">\n'
            f'            <Text weight="semibold" size="sm">{xml_esc(title)}</Text>\n'
            f'            <Text size="xs" color="text-muted">{xml_esc(cat.title())}</Text>\n'
            f'          </Col>\n'
            f'        </Item>'
        )
    quick_xml = "\n".join(quick_items)

    return f"""<Shell dir="col" w="grow" h="grow" theme="slate">
  <Param name="page" value="overview" url="query" history="push" />
  <Param name="search_open" value="false" />

  <Row h="fixed(48)" pad="0 4" gap="3" align="center" bg="surface-raised" border_b="subtle">
    <Text weight="bold" size="lg">lexell.net</Text>
    <Badge variant="primary" label="LexView" />

    <Input id="q" w="fixed(320)" placeholder="Search 16 docs &amp; sections... ( / )"
           on:focus="set(search_open = true)"
           trigger="input delay:120ms" concurrency="latest"
           get="/site/search?q={{q}}" target="#results" swap="replace" />

    <Spacer w="grow(1)" />
    <Button id="btn-github" variant="ghost" label="GitHub" navigate="https://github.com/busterwood/lexell" />
  </Row>

  <Popover id="search_popover" open="{{search_open}}" anchor="q" align="bottom-start" w="fixed(400)" dismiss="light">
    <Scroll id="results" h="fit(0..340)" arrow_nav="vertical"
            on:pick="set(page = event.id); set(search_open = false)">
      <Col gap="1">
{quick_xml}
      </Col>
    </Scroll>
  </Popover>

  <Row w="grow" h="grow(1)">
    <Viewport w="fixed(240)" resize="end(200..340)" h="grow" bg="surface" border_end="subtle">
      <Mount module="nav" src="/site/nav.lexsh" defer="eager"
             bind:active="{{page}}" on:select="set(page = event.id)" />
    </Viewport>

    <Viewport w="grow(1)" h="grow" bg="bg">
      <Mount slot="reader" src="/site/docs/{{page}}.lexd" defer="eager" expect="doc" />
    </Viewport>
  </Row>
</Shell>
"""


def build_index_html() -> str:
    return r"""<!doctype html>
<html lang="en" data-theme="slate">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<meta name="robots" content="noindex, nofollow, noarchive" />
<title>lexell.net — Powered by LexView (WebGL2 + WASM)</title>
<style>
  :root {
    --bar-bg: #0b1017; --bar-border: #1e293b; --bar-text: #e2e8f0; --bar-muted: #94a3b8;
    --btn-bg: #162030; --btn-active: #2563eb; --btn-active-text: #ffffff;
    --slot-bg: #141c29; --slot-border: #334561; --slot-text: #e6edf7; --slot-muted: #9aa8be; --slot-accent: #3b82f6;
    --panel-bg: #0f1520; --code-bg: #0a0f18; --ok: #22c55e; --warn: #f59e0b;
  }
  html[data-theme="obsidian"] {
    --bar-bg: #060608; --bar-border: #20202a; --bar-text: #fafafa; --bar-muted: #a1a1aa;
    --btn-bg: #181820; --btn-active: #6366f1; --btn-active-text: #ffffff;
    --slot-bg: #111116; --slot-border: #363646; --slot-text: #fafafa; --slot-muted: #a1a1aa; --slot-accent: #818cf8;
    --panel-bg: #0c0c10; --code-bg: #07070a;
  }
  html[data-theme="nordic"] {
    --bar-bg: #e2e8f0; --bar-border: #cbd5e1; --bar-text: #0f172a; --bar-muted: #475569;
    --btn-bg: #ffffff; --btn-active: #2563eb; --btn-active-text: #ffffff;
    --slot-bg: #f8fafc; --slot-border: #cbd5e1; --slot-text: #0f172a; --slot-muted: #475569; --slot-accent: #2563eb;
    --panel-bg: #f1f5f9; --code-bg: #ffffff;
  }
  html[data-theme="sepia"] {
    --bar-bg: #e8dcc6; --bar-border: #cbb99a; --bar-text: #2c241b; --bar-muted: #5c4f3e;
    --btn-bg: #f6efe1; --btn-active: #9a4d1e; --btn-active-text: #fffaf0;
    --slot-bg: #f4ead6; --slot-border: #c8b493; --slot-text: #2c241b; --slot-muted: #5c4f3e; --slot-accent: #9a4d1e;
    --panel-bg: #efe4ce; --code-bg: #faf4e8;
  }
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body {
    width: 100%; height: 100%; height: 100dvh; overflow: hidden;
    font-family: Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
    background: var(--bar-bg); color: var(--bar-text);
  }
  body { display: flex; flex-direction: column; }

  #host-bar {
    min-height: 38px; display: flex; align-items: center; gap: 5px; padding: 4px 8px;
    background: var(--bar-bg); border-bottom: 1px solid var(--bar-border);
    font-size: 11.5px; user-select: none; overflow-x: auto; flex-shrink: 0;
    scrollbar-width: none; -webkit-overflow-scrolling: touch;
  }
  #host-bar::-webkit-scrollbar { display: none; }
  .brand { font-weight: 700; letter-spacing: 0.01em; display: flex; align-items: center; gap: 6px; margin-right: 2px; flex-shrink: 0; }
  .brand-dot { width: 7px; height: 7px; border-radius: 50%; background: var(--slot-accent); }
  .seg { display: flex; gap: 2px; background: rgba(128,128,128,0.12); padding: 2px; border-radius: 6px; flex-shrink: 0; }
  .seg button, .pill-btn {
    border: none; background: transparent; color: var(--bar-muted);
    padding: 3px 7px; border-radius: 4px; font-size: 11px; font-weight: 600; cursor: pointer; white-space: nowrap;
  }
  .seg button.active, .pill-btn.active { background: var(--btn-active); color: var(--btn-active-text); }
  .seg button:hover:not(.active), .pill-btn:hover:not(.active) { color: var(--bar-text); }
  .pill-btn { border: 1px solid var(--bar-border); background: var(--btn-bg); color: var(--bar-text); border-radius: 5px; flex-shrink: 0; }
  .scale-group { display: flex; align-items: center; gap: 2px; flex-shrink: 0; }
  .scale-group button {
    border: 1px solid var(--bar-border); background: var(--btn-bg); color: var(--bar-text);
    padding: 3px 5px; border-radius: 4px; font-size: 10.5px; font-weight: 600; cursor: pointer;
  }
  .scale-val { min-width: 30px; text-align: center; color: var(--bar-muted); font-variant-numeric: tabular-nums; font-size: 10.5px; }
  .spacer { flex: 1; min-width: 2px; }
  #telemetry {
    font-family: ui-monospace, "SFMono-Regular", Menlo, Consolas, monospace;
    font-size: 10px; color: var(--bar-muted); background: rgba(128,128,128,0.10);
    border: 1px solid var(--bar-border); padding: 3px 7px; border-radius: 999px; white-space: nowrap; flex-shrink: 0;
  }
  @media (max-width: 1160px) { #telemetry { display: none; } }

  #mobile-bar, #mobile-mail-bar {
    display: none; align-items: center; gap: 6px; padding: 6px 8px;
    background: var(--panel-bg); border-bottom: 1px solid var(--bar-border); flex-shrink: 0;
  }
  #mobile-bar .seg, #mobile-mail-bar .seg { width: 100%; }
  #mobile-bar .seg button, #mobile-mail-bar .seg button { flex: 1; padding: 6px 8px; font-size: 12px; }
  body.mobile-site #mobile-bar { display: flex; }
  body.mobile-mail #mobile-mail-bar { display: flex; }

  #workspace { display: flex; flex: 1; min-height: 0; width: 100%; position: relative; overflow: hidden; }
  #surface { display: block; width: 100%; height: 100%; touch-action: none; }
  #playground-pane {
    display: none; width: 42%; min-width: 320px; max-width: 600px; height: 100%;
    flex-direction: column; background: var(--panel-bg); border-right: 1px solid var(--bar-border); flex-shrink: 0;
  }
  #workspace.playground-open #playground-pane { display: flex; }
  .pg-bar {
    display: flex; align-items: center; gap: 6px; padding: 7px 10px;
    border-bottom: 1px solid var(--bar-border); background: var(--bar-bg);
  }
  #pg-editor {
    flex: 1; width: 100%; resize: none; border: none; outline: none; padding: 12px 14px;
    background: var(--code-bg); color: var(--bar-text);
    font-family: ui-monospace, "JetBrains Mono", "SFMono-Regular", Menlo, Consolas, monospace;
    font-size: 12px; line-height: 1.55; tab-size: 2;
  }
  .pg-status {
    display: flex; align-items: center; gap: 6px; flex-wrap: wrap;
    padding: 7px 10px; border-top: 1px solid var(--bar-border); background: var(--bar-bg);
    font-family: ui-monospace, "SFMono-Regular", Menlo, Consolas, monospace; font-size: 10.5px; color: var(--bar-muted);
  }
  .pg-chip {
    padding: 2px 7px; border-radius: 999px; background: rgba(128,128,128,0.14);
    border: 1px solid var(--bar-border); color: var(--bar-text); font-weight: 600;
  }
  .pg-chip-ok { background: rgba(34,197,94,0.14); border-color: rgba(34,197,94,0.4); color: var(--ok); }
  .pg-chip-warn { background: rgba(245,158,11,0.16); border-color: rgba(245,158,11,0.45); color: var(--warn); }

  #stage { position: relative; flex: 1; min-width: 0; min-height: 0; height: 100%; overflow: hidden; }
  #slot-layer { position: absolute; inset: 0; pointer-events: none; overflow: hidden; }
  #lv-native-input {
    display: none; position: absolute; z-index: 20;
    background: transparent; border: none; outline: none;
    color: transparent; caret-color: var(--slot-accent);
    padding: 0 12px; font-size: 13.5px;
    font-family: Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
  }
  .lv-slot {
    position: absolute; top: 0; left: 0; pointer-events: auto;
    border-radius: 10px; background: var(--slot-bg); border: 1px solid var(--slot-border);
    color: var(--slot-text); display: flex; flex-direction: column; justify-content: space-between;
    padding: 12px 16px; overflow: hidden;
  }
  .lv-slot-lexw { padding: 0; border: none; background: transparent; }
  .lv-slot-real-img { padding: 0; border: none; background: transparent; }
  .lv-slot-img {
    background: linear-gradient(135deg, rgba(59,130,246,0.14), rgba(16,185,129,0.08)), var(--slot-bg);
    border-style: dashed;
  }
  .lv-img-center {
    flex: 1; display: flex; flex-direction: column; align-items: center; justify-content: center;
    gap: 4px; text-align: center; font-size: 12px; color: var(--slot-muted);
  }
  .lv-img-center strong { font-size: 14px; color: var(--slot-text); }
  .lv-slot-top { display: flex; align-items: center; justify-content: space-between; gap: 10px; }
  .lv-pill {
    font-size: 10px; font-weight: 700; letter-spacing: 0.05em; padding: 3px 8px;
    border-radius: 999px; background: rgba(148,163,184,0.16); color: var(--slot-muted); white-space: nowrap;
  }
  .lv-pill-ok { background: rgba(34,197,94,0.18); color: #22c55e; }
  .lv-uri {
    font-family: ui-monospace, "SFMono-Regular", Menlo, Consolas, monospace;
    font-size: 10.5px; color: var(--slot-muted); overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
  }
  .lv-slot-video {
    background: linear-gradient(145deg, #0b1220 0%, #162235 100%);
    color: #f1f5f9; border-color: #2b3c56;
  }
  .lv-video-center { flex: 1; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 8px; text-align: center; }
  .lv-play-btn {
    width: 52px; height: 52px; border-radius: 50%; background: rgba(59,130,246,0.92);
    color: #fff; display: flex; align-items: center; justify-content: center; font-size: 20px; padding-left: 3px;
    box-shadow: 0 6px 20px rgba(37,99,235,0.4);
  }
  .lv-play-btn.lv-playing { background: rgba(34,197,94,0.92); padding-left: 0; font-size: 16px; }
  .lv-video-title { font-size: 14px; font-weight: 600; color: #f8fafc; }
  .lv-video-sub { font-size: 11.5px; color: #94a3b8; }
  .lv-video-bar { display: flex; align-items: center; gap: 10px; font-size: 10.5px; color: #94a3b8; font-family: ui-monospace, monospace; }
  .lv-scrub { flex: 1; height: 4px; border-radius: 2px; background: rgba(255,255,255,0.16); overflow: hidden; }
  .lv-scrub-fill { width: 28%; height: 100%; background: #3b82f6; }

  #source-drawer {
    display: none; position: fixed; top: 38px; right: 0; bottom: 0;
    width: min(650px, 56vw); min-width: 340px; z-index: 40;
    background: var(--panel-bg); border-left: 1px solid var(--bar-border);
    box-shadow: -12px 0 36px rgba(0,0,0,0.45); flex-direction: column; overflow: hidden;
  }
  #source-drawer.open { display: flex; }
  .drw-head {
    display: flex; align-items: center; justify-content: space-between; gap: 8px;
    padding: 9px 14px; background: var(--bar-bg); border-bottom: 1px solid var(--bar-border);
  }
  .drw-title { font-size: 12.5px; font-weight: 700; display: flex; align-items: center; gap: 8px; }
  .drw-body { flex: 1; overflow-y: auto; padding: 8px 12px; display: flex; flex-direction: column; gap: 8px; }
  .drw-card {
    background: var(--code-bg); border: 1px solid var(--bar-border); border-radius: 8px;
    display: flex; flex-direction: column; overflow: hidden;
  }
  .drw-card-h {
    display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap;
    padding: 5px 10px; background: rgba(128,128,128,0.08); border-bottom: 1px solid var(--bar-border);
    font-size: 11px; font-weight: 700; color: var(--bar-text);
  }
  .drw-pre {
    margin: 0; padding: 7px 10px; font-size: 10.5px; line-height: 1.42;
    font-family: ui-monospace, "JetBrains Mono", "SFMono-Regular", Menlo, Consolas, monospace;
    color: var(--bar-text); overflow: auto; max-height: 220px; white-space: pre;
  }
  .drw-hex { color: var(--bar-muted); max-height: 120px; }

  @media (max-width: 768px) {
    #host-bar { flex-wrap: wrap; row-gap: 4px; column-gap: 4px; padding: 5px 6px; overflow-x: visible; }
    #host-bar .spacer, .brand, .scale-val, #mode-seg .lbl-full, #source-btn .lbl-full { display: none; }
    .seg button, .pill-btn { padding: 4px 7px; font-size: 11px; }
    .scale-group button { padding: 4px 6px; font-size: 10.5px; }
    #workspace.playground-open { flex-direction: column; }
    #playground-pane { width: 100%; min-width: 0; max-width: none; height: 38%; border-right: none; border-bottom: 1px solid var(--bar-border); }
    #source-drawer { top: 0; left: 0; right: 0; bottom: 0; width: 100%; min-width: 0; border-left: none; }
  }
</style>
</head>
<body>
  <header id="host-bar">
    <div class="brand"><span class="brand-dot"></span>lexell.net</div>
    <div class="seg" id="mode-seg">
      <button data-mode="site" class="active">Docs<span class="lbl-full"> (16)</span></button>
      <button data-mode="mail">Mail<span class="lbl-full"> Demo</span></button>
      <button data-mode="cap">CAP<span class="lbl-full"> .lexw</span></button>
      <button data-mode="playground">Playground</button>
    </div>
    <div class="seg" id="theme-seg">
      <button data-theme="slate" class="active">Slate</button>
      <button data-theme="obsidian">Obsidian</button>
      <button data-theme="nordic">Nordic</button>
      <button data-theme="sepia">Sepia</button>
    </div>
    <button class="pill-btn" id="rtl-btn" title="Mirror logical layout coordinates (LTR / RTL)">LTR</button>
    <div class="scale-group">
      <button id="scale-dec" title="Decrease reader text scale">A−</button>
      <span class="scale-val" id="scale-val">100%</span>
      <button id="scale-inc" title="Increase reader text scale">A+</button>
    </div>
    <button class="pill-btn" id="source-btn" title="Inspect active .lexd / .lexsh source and binary TLV"><span class="lbl-full">View Source / </span>TLV</button>
    <div class="spacer"></div>
    <div id="telemetry">loading lexview.wasm…</div>
  </header>

  <div id="mobile-bar" aria-label="Mobile Navigation">
    <div class="seg" id="mobile-pane-seg">
      <button data-pane="nav">Menu</button>
      <button data-pane="reader" class="active">Document</button>
    </div>
  </div>

  <div id="mobile-mail-bar" aria-label="Mobile Mail Panes">
    <div class="seg" id="mobile-mail-pane-seg">
      <button data-pane="folders">Folders</button>
      <button data-pane="threads" class="active">Threads</button>
      <button data-pane="reader">Message</button>
    </div>
  </div>

  <div id="workspace">
    <aside id="playground-pane">
      <div class="pg-bar">
        <div class="seg" id="pg-mode-seg">
          <button data-pg="lexsh" class="active">.lexsh</button>
          <button data-pg="lexd">.lexd</button>
        </div>
        <button class="pill-btn" id="pg-load-active">Load Current Doc</button>
      </div>
      <textarea id="pg-editor" spellcheck="false" aria-label="Live LexShell / LexDoc source"></textarea>
      <div class="pg-status">
        <span class="pg-chip" id="pg-stat-layout">0.0 ms</span>
        <span class="pg-chip" id="pg-stat-quads">0 quads</span>
        <span class="pg-chip pg-chip-ok" id="pg-stat-banned">0 banned attrs</span>
      </div>
    </aside>

    <main id="stage">
      <canvas id="surface"></canvas>
      <div id="slot-layer"></div>
      <input id="lv-native-input" type="text" autocomplete="off" spellcheck="false" />
    </main>
  </div>

  <aside id="source-drawer" aria-label="View Source and Binary TLV Inspector">
    <div class="drw-head">
      <div class="drw-title">
        <span>View Source / Binary TLV</span>
        <span class="pg-chip pg-chip-ok" id="drw-rt-badge">Principle 7 · Lossless ✓</span>
      </div>
      <button class="pill-btn" id="drw-close">Close ✕</button>
    </div>
    <div class="drw-body">
      <div class="drw-card">
        <div class="drw-card-h">
          <span id="drw-src-title">Canonical Source</span>
          <span class="pg-chip" id="drw-src-ct">text/lex-doc</span>
        </div>
        <pre class="drw-pre" id="drw-src-pre"></pre>
      </div>
      <div class="drw-card" id="drw-tlv-card">
        <div class="drw-card-h">
          <span id="drw-tlv-title">Shell Wire Frame (LVT1 Binary TLV)</span>
          <span class="pg-chip" id="drw-tlv-meta">0 B</span>
        </div>
        <pre class="drw-pre drw-hex" id="drw-hex-pre"></pre>
      </div>
      <div class="drw-card" id="drw-dec-card">
        <div class="drw-card-h">
          <span>1-to-1 Decoded .lexsh (lv_decode_tlv_to_text)</span>
          <span class="pg-chip pg-chip-ok" id="drw-dec-meta">idempotent ✓</span>
        </div>
        <pre class="drw-pre" id="drw-dec-pre"></pre>
      </div>
    </div>
  </aside>

  <script type="module">
    import { LexViewHost } from './lexview-host.js';
    import { DemoBackend } from './demo-backend.js';

    const PLAYGROUND_SAMPLE = `<Shell dir="col" w="grow" h="grow" theme="slate">
  <Row h="fixed(48)" pad="0 4" gap="2" align="center" bg="surface-raised" border_b="subtle">
    <Text weight="bold" size="lg">LexView Live Playground</Text>
    <Badge variant="primary" label="Zero-CLS" />
    <Spacer w="grow(1)" />
    <Button variant="primary" label="GitHub" navigate="https://github.com/busterwood/lexell" />
  </Row>
  <Scroll id="pg-scroll" w="grow" h="grow(1)" pad="4" gap="3">
    <Card pad="4" gap="2">
      <Text weight="bold" size="md">Edit .lexsh or switch to .lexd to test live tables &amp; images</Text>
      <Image src="/media/juno-106-hero.avif" aspect="16:9" w="grow" h="fit" />
      <FileInput accept="image/*" max_dim="2048" name="photos" strip_exif="true" />
    </Card>
  </Scroll>
</Shell>`;

    const qp = new URLSearchParams(location.search);
    let currentMode = ['mail', 'cap', 'playground'].includes(qp.get('demo')) ? qp.get('demo') : 'site';
    let currentPage = qp.get('page') || 'overview';
    let currentTheme = ['slate', 'obsidian', 'nordic', 'sepia'].includes(qp.get('theme')) ? qp.get('theme') : 'slate';
    let currentScale = Math.max(85, Math.min(140, Number(qp.get('scale')) || 100));
    let currentRtl = qp.get('rtl') === '1';
    let mobilePane = qp.get('pane') === 'nav' ? 'nav' : 'reader';
    let mobileMailPane = ['folders', 'threads', 'reader'].includes(qp.get('pane')) ? qp.get('pane') : 'threads';
    let activeFolder = qp.get('folder') || 'inbox';
    let activeThread = qp.get('thread') || 'msg-402';
    let sourceOpen = qp.get('source') === '1';
    let pgKind = 'lexsh';
    let lastIsMobile = window.innerWidth <= 768;

    const workspaceEl = document.getElementById('workspace');
    const canvas = document.getElementById('surface');
    const slotLayer = document.getElementById('slot-layer');
    const nativeInput = document.getElementById('lv-native-input');
    const telemetryEl = document.getElementById('telemetry');
    const scaleValEl = document.getElementById('scale-val');
    const rtlBtn = document.getElementById('rtl-btn');
    const sourceBtn = document.getElementById('source-btn');
    const sourceDrawer = document.getElementById('source-drawer');
    const pgEditor = document.getElementById('pg-editor');

    const backend = new DemoBackend();
    const docCache = new Map();
    let siteShellSrc = '';
    let navShellSrc = '';
    let searchIndex = [];
    let activeDocSrc = '';
    let activeShellSrc = '';
    let activeRoute = '/site/docs/overview.lexd';

    function isMobile() { return window.innerWidth <= 768; }
    function xmlEsc(s) {
      return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
    }

    async function fetchText(url) {
      const r = await fetch(url);
      if (!r.ok) throw new Error(`HTTP ${r.status} fetching ${url}`);
      return r.text();
    }

    async function loadDocText(slug) {
      if (docCache.has(slug)) return docCache.get(slug);
      try {
        const txt = await fetchText(`./docs/${slug}.lexd`);
        if (docCache.size >= 3) docCache.delete(docCache.keys().next().value);
        docCache.set(slug, txt);
        return txt;
      } catch {
        const fallback = await fetchText('./docs/overview.lexd');
        if (docCache.size >= 3) docCache.delete(docCache.keys().next().value);
        docCache.set('overview', fallback);
        return fallback;
      }
    }

    function buildMobileSiteShell(pane, page) {
      const mountXml = pane === 'nav'
        ? `<Viewport w="grow(1)" h="grow" bg="surface">
      <Mount module="nav" src="/site/nav.lexsh" defer="eager"
             bind:active="{page}" on:select="set(page = event.id)" />
    </Viewport>`
        : `<Viewport w="grow(1)" h="grow" bg="bg">
      <Mount slot="reader" src="/site/docs/{page}.lexd" defer="eager" expect="doc" />
    </Viewport>`;

      return `<Shell dir="col" w="grow" h="grow" theme="${currentTheme}">
  <Param name="page" value="${xmlEsc(page)}" url="query" history="push" />
  <Param name="search_open" value="false" />
  <Row h="fixed(44)" pad="0 3" gap="2" align="center" bg="surface-raised" border_b="subtle">
    <Text weight="bold" size="md">lexell.net</Text>
    <Input id="q" w="grow(1)" placeholder="Search docs..."
           on:focus="set(search_open = true)"
           trigger="input delay:120ms" concurrency="latest"
           get="/site/search?q={q}" target="#results" swap="replace" />
  </Row>
  <Popover id="search_popover" open="{search_open}" anchor="q" align="bottom-start" w="match-anchor" dismiss="light">
    <Scroll id="results" h="fit(0..280)" arrow_nav="vertical"
            on:pick="set(page = event.id); set(search_open = false)">
      ${buildSearchFragment('')}
    </Scroll>
  </Popover>
  <Row w="grow" h="grow(1)">
    ${mountXml}
  </Row>
</Shell>`;
    }

    function buildMobileMailShell(pane, folder, thread) {
      const mountXml = pane === 'folders'
        ? `<Viewport w="grow(1)" h="grow" bg="surface">
      <Mount module="folders" src="/mail/folders" defer="eager"
             bind:active="{folder}" on:select="set(folder = event.id)" />
    </Viewport>`
        : pane === 'threads'
        ? `<Viewport w="grow(1)" h="grow" bg="bg">
      <Mount module="threads" src="/mail/{folder}/threads" defer="eager"
             bind:selected="{thread}" on:select="set(thread = event.id)" />
    </Viewport>`
        : `<Viewport w="grow(1)" h="grow" bg="bg">
      <Mount slot="reader" src="/mail/messages/{thread}" defer="eager" expect="doc" />
    </Viewport>`;

      return `<Shell dir="col" w="grow" h="grow" theme="${currentTheme}">
  <Param name="folder" value="${xmlEsc(folder)}" url="path" history="push" />
  <Param name="thread" value="${xmlEsc(thread)}" url="query" history="push" />
  <Param name="search_open" value="false" />
  <Param name="compose_open" value="false" />
  <Row h="fixed(46)" pad="0 3" gap="2" align="center" bg="surface-raised" border_b="subtle">
    <Text weight="bold" size="md">Mail</Text>
    <Input id="q" w="grow(1)" placeholder="Search messages..."
           on:focus="set(search_open = true)"
           trigger="input delay:120ms" concurrency="latest"
           get="/mail/search?q={q}" target="#results" swap="replace" />
    <Button id="btn-compose" variant="primary" label="New" action="open(#compose_modal)" />
  </Row>
  <Popover id="search_popover" open="{search_open}" anchor="q" align="bottom-start" w="match-anchor" dismiss="light">
    <Scroll id="results" h="fit(0..280)" arrow_nav="vertical"
            on:pick="set(thread = event.id); set(search_open = false)">
      ${backend.searchFragment('')}
    </Scroll>
  </Popover>
  <Popover id="compose_modal" open="{compose_open}" anchor="btn-compose" align="bottom-end" w="fixed(320)" dismiss="light">
    <Col pad="2" gap="2">
      <Row w="grow" align="center">
        <Text weight="bold" size="md">New Message</Text>
        <Spacer w="grow(1)" />
        <Button variant="ghost" label="Close" action="close(#compose_modal)" />
      </Row>
      <Divider />
      <Col gap="1">
        <Text size="xs" color="text-dim">TO</Text>
        <Input id="compose_to" w="grow" placeholder="team@lexview.dev" value="core-eng@lexview.dev" />
      </Col>
      <Col gap="1">
        <Text size="xs" color="text-dim">SUBJECT</Text>
        <Input id="compose_subject" w="grow" placeholder="Subject..." value="Mobile Mail Check" />
      </Col>
      <Row w="grow" pad="2 0 0 0" gap="2" align="center">
        <Spacer w="grow(1)" />
        <Button variant="primary" label="Send" action="send_compose" />
      </Row>
    </Col>
  </Popover>
  <Row w="grow" h="grow(1)">
    ${mountXml}
  </Row>
</Shell>`;
    }

    function buildSearchFragment(query) {
      const q = (query || '').trim().toLowerCase();
      const hits = [];
      for (const entry of searchIndex) {
        if (!q) {
          hits.push({ slug: entry.slug, title: entry.title, sub: entry.category });
          continue;
        }
        const hayTitle = entry.title.toLowerCase();
        const hayCat = entry.category.toLowerCase();
        const haySum = (entry.summary || '').toLowerCase();
        const matchHeading = (entry.headings || []).find((h) => h.toLowerCase().includes(q));
        if (hayTitle.includes(q) || entry.slug.includes(q) || hayCat.includes(q) || matchHeading || haySum.includes(q)) {
          const score = hayTitle.includes(q) ? 0 : (matchHeading ? 1 : 2);
          hits.push({
            score,
            slug: entry.slug,
            title: entry.title,
            sub: matchHeading ? `${entry.category} · § ${matchHeading}` : entry.category,
          });
        }
      }
      if (q) hits.sort((a, b) => (a.score ?? 9) - (b.score ?? 9));
      const top = hits.slice(0, 8);
      if (!top.length) {
        return `<Col gap="1" pad="2"><Text size="sm" color="text-muted">No matching documents for &quot;${xmlEsc(query)}&quot;</Text></Col>`;
      }
      return `<Col gap="1">\n${top.map((h) =>
        `  <Item id="${xmlEsc(h.slug)}" pad="2 3"><Col gap="1"><Text weight="semibold" size="sm">${xmlEsc(h.title)}</Text><Text size="xs" color="text-muted">${xmlEsc(h.sub)}</Text></Col></Item>`
      ).join('\n')}\n</Col>`;
    }

    function pushUrl(replace = false) {
      const u = new URL(location.href);
      if (currentMode === 'site') {
        u.searchParams.delete('demo');
        u.searchParams.set('page', currentPage);
      } else {
        u.searchParams.set('demo', currentMode);
        u.searchParams.delete('page');
      }
      if (currentTheme !== 'slate') u.searchParams.set('theme', currentTheme);
      else u.searchParams.delete('theme');
      if (currentScale !== 100) u.searchParams.set('scale', String(currentScale));
      else u.searchParams.delete('scale');
      if (currentRtl) u.searchParams.set('rtl', '1');
      else u.searchParams.delete('rtl');
      if (replace) history.replaceState({ mode: currentMode, page: currentPage }, '', u.toString());
      else history.pushState({ mode: currentMode, page: currentPage }, '', u.toString());
    }

    function syncControls() {
      document.documentElement.dataset.theme = currentTheme;
      document.querySelectorAll('#mode-seg button').forEach((b) => b.classList.toggle('active', b.dataset.mode === currentMode));
      document.querySelectorAll('#theme-seg button').forEach((b) => b.classList.toggle('active', b.dataset.theme === currentTheme));
      document.querySelectorAll('#mobile-pane-seg button').forEach((b) => b.classList.toggle('active', b.dataset.pane === mobilePane));
      document.querySelectorAll('#mobile-mail-pane-seg button').forEach((b) => b.classList.toggle('active', b.dataset.pane === mobileMailPane));
      document.querySelectorAll('#pg-mode-seg button').forEach((b) => b.classList.toggle('active', b.dataset.pg === pgKind));
      document.body.classList.toggle('mobile-site', currentMode === 'site' && isMobile());
      document.body.classList.toggle('mobile-mail', currentMode === 'mail' && isMobile());
      workspaceEl.classList.toggle('playground-open', currentMode === 'playground');
      sourceBtn.classList.toggle('active', sourceOpen);
      sourceDrawer.classList.toggle('open', sourceOpen);
      rtlBtn.textContent = currentRtl ? 'RTL' : 'LTR';
      rtlBtn.classList.toggle('active', currentRtl);
      scaleValEl.textContent = `${currentScale}%`;
    }

    function formatHexDump(bytes, maxBytes = 256) {
      const lim = Math.min(bytes.length, maxBytes);
      const lines = [];
      for (let i = 0; i < lim; i += 16) {
        const off = i.toString(16).padStart(4, '0');
        let hex = '', asc = '';
        for (let j = 0; j < 16; j++) {
          if (i + j < lim) {
            const b = bytes[i + j];
            hex += b.toString(16).padStart(2, '0') + (j === 7 ? '  ' : ' ');
            asc += (b >= 32 && b < 127) ? String.fromCharCode(b) : '.';
          } else hex += (j === 7 ? '    ' : '   ');
        }
        lines.push(`${off}  ${hex} |${asc}|`);
      }
      if (bytes.length > lim) lines.push(`... (${bytes.length - lim} more bytes)`);
      return lines.join('\n');
    }

    function withBytes(u8, fn) {
      const p = host.ex.wasm_alloc(Math.max(1, u8.length));
      if (u8.length > 0) new Uint8Array(host.memory.buffer, p >>> 0, u8.length).set(u8);
      try { return fn(p, u8.length); } finally { host.ex.wasm_free(p); }
    }

    function refreshInspector() {
      if (!sourceOpen || !host.ex) return;
      const showingDoc = currentMode === 'site' || currentMode === 'cap' || (currentMode === 'playground' && pgKind === 'lexd');
      document.getElementById('drw-src-title').textContent = `1. Active Source (${activeRoute})`;
      document.getElementById('drw-src-ct').textContent = showingDoc ? 'Content-Type: text/lex-doc' : 'Content-Type: text/lex-shell';
      document.getElementById('drw-src-pre').textContent = (showingDoc ? activeDocSrc : activeShellSrc).slice(0, 12000);

      const shellToInspect = activeShellSrc || siteShellSrc;
      const len1 = host.withWasmStr(shellToInspect, (p, n) => host.ex.lv_encode_tlv(p, n));
      const ptr1 = host.ex.lv_tlv_buf_ptr() >>> 0;
      const bytes1 = len1 > 0 ? new Uint8Array(host.memory.buffer.slice(ptr1, ptr1 + len1)) : new Uint8Array(0);
      const decLen = withBytes(bytes1, (p, n) => host.ex.lv_decode_tlv_to_text(p, n));
      const decoded = decLen > 0 ? host.readStr(host.ex.lv_tlv_text_ptr() >>> 0, decLen) : '';

      document.getElementById('drw-tlv-meta').textContent = `${bytes1.length} B LVT1`;
      document.getElementById('drw-hex-pre').textContent = formatHexDump(bytes1, 256);
      document.getElementById('drw-dec-pre').textContent = decoded;
    }

    async function navigateToPage(slug, push = true) {
      if (slug === 'demo-mail') { await switchMode('mail', push); return; }
      if (slug === 'demo-cap') { await switchMode('cap', push); return; }
      if (slug === 'demo-playground') { await switchMode('playground', push); return; }

      const valid = searchIndex.some((d) => d.slug === slug);
      currentPage = valid ? slug : 'overview';
      const entry = searchIndex.find((d) => d.slug === currentPage);
      document.title = entry ? `${entry.title} — lexell.net (LexView)` : 'lexell.net — Powered by LexView';
      const docSrc = await loadDocText(currentPage);
      activeDocSrc = docSrc;
      activeRoute = `/site/docs/${currentPage}.lexd`;
      host.mountStream(`/site/docs/${currentPage}.lexd`, 2, docSrc);
      host.setParam('page', currentPage);
      if (push) pushUrl(false);

      if (isMobile() && currentMode === 'site' && mobilePane !== 'reader') {
        mobilePane = 'reader';
        await loadSiteMode(false);
        return;
      }
      host.render();
      refreshInspector();
    }

    async function loadSiteMode(push = false) {
      currentMode = 'site';
      syncControls();
      const mobile = isMobile();
      activeShellSrc = mobile ? buildMobileSiteShell(mobilePane, currentPage) : siteShellSrc;
      host.loadShell(activeShellSrc);
      host.setParam('page', currentPage);
      host.mountStream('/site/nav.lexsh', 1, navShellSrc);
      const docSrc = await loadDocText(currentPage);
      activeDocSrc = docSrc;
      activeRoute = `/site/docs/${currentPage}.lexd`;
      host.mountStream(`/site/docs/${currentPage}.lexd`, 2, docSrc);
      const entry = searchIndex.find((d) => d.slug === currentPage);
      document.title = entry ? `${entry.title} — lexell.net (LexView)` : 'lexell.net — Powered by LexView';
      host.setTheme(currentTheme);
      host.setRtl(currentRtl);
      host.setReaderScale(currentScale);
      if (push) pushUrl(false);
      host.render();
      refreshInspector();
    }

    async function switchMode(mode, push = true) {
      currentMode = mode;
      syncControls();
      if (mode === 'site') {
        await loadSiteMode(push);
        return;
      }
      if (mode === 'mail') {
        await loadMailMode(push);
        return;
      } else if (mode === 'cap') {
        const capSrc = await backend.fetchStatic('./demos/cap-theorem.lexd');
        activeDocSrc = capSrc;
        activeRoute = '/demos/cap-theorem.lexd';
        document.title = 'CAP Theorem Sandbox (.lexw) — LexView';
        host.loadDoc(capSrc);
      } else if (mode === 'playground') {
        if (!pgEditor.value) pgEditor.value = PLAYGROUND_SAMPLE;
        renderPlayground();
        if (push) pushUrl(false);
        return;
      }
      host.setTheme(currentTheme);
      host.setRtl(currentRtl);
      host.setReaderScale(currentScale);
      if (push) pushUrl(false);
      host.render();
      refreshInspector();
    }

    async function loadMailMode(push = false) {
      currentMode = 'mail';
      syncControls();
      const mobile = isMobile();
      const [shell, folders, threads, activeMsg] = await Promise.all([
        mobile
          ? Promise.resolve(buildMobileMailShell(mobileMailPane, activeFolder, activeThread))
          : backend.fetchStatic('./demos/mail.lexsh'),
        backend.getStream('/mail/folders', { expect: 'shell' }),
        backend.getStream(`/mail/${activeFolder}/threads`, { expect: 'shell' }),
        backend.getStream(`/mail/messages/${activeThread}`, { expect: 'doc' }),
      ]);
      activeShellSrc = shell;
      activeRoute = mobile ? `/demos/mail.lexsh?pane=${mobileMailPane}` : '/demos/mail.lexsh';
      document.title = 'Mail Workspace Demo — LexView';
      host.loadShell(shell);
      host.setParam('folder', activeFolder);
      host.setParam('thread', activeThread);
      if (folders?.ok) host.mountStream('/mail/folders', 1, folders.body);
      if (threads?.ok) host.mountStream(`/mail/${activeFolder}/threads`, 1, threads.body);
      if (activeMsg?.ok) host.mountStream(`/mail/messages/${activeThread}`, 2, activeMsg.body);
      host.setTheme(currentTheme);
      host.setRtl(currentRtl);
      host.setReaderScale(currentScale);
      if (push) pushUrl(false);
      host.render();
      refreshInspector();
    }

    function renderPlayground() {
      const src = pgEditor.value;
      if (pgKind === 'lexsh') {
        activeShellSrc = src;
        activeRoute = '/playground/live.lexsh';
        host.loadShell(src);
      } else {
        activeDocSrc = src;
        activeRoute = '/playground/live.lexd';
        host.loadDoc(src);
      }
      host.setTheme(currentTheme);
      host.setRtl(currentRtl);
      host.setReaderScale(currentScale);
      host.render();
      refreshInspector();
    }

    async function handleHostEvent(ev) {
      if (ev.kind === 1) { // EVT_PARAM_CHANGE
        if (ev.a === 'page' && currentMode === 'site') {
          await navigateToPage(ev.b, true);
        } else if (ev.a === 'folder' && currentMode === 'mail') {
          activeFolder = ev.b;
          const first = backend.firstThreadForFolder(ev.b);
          activeThread = first;
          host.setParam('thread', first);
          const [tS, mS] = await Promise.all([
            backend.getStream(`/mail/${ev.b}/threads`, { expect: 'shell' }),
            backend.getStream(`/mail/messages/${first}`, { expect: 'doc' }),
          ]);
          if (tS?.ok) host.mountStream(`/mail/${ev.b}/threads`, 1, tS.body);
          if (mS?.ok) host.mountStream(`/mail/messages/${first}`, 2, mS.body);
          if (isMobile()) {
            mobileMailPane = 'threads';
            await loadMailMode(false);
            return;
          }
          host.render();
        } else if (ev.a === 'thread' && currentMode === 'mail') {
          activeThread = ev.b;
          const mS = await backend.getStream(`/mail/messages/${ev.b}`, { expect: 'doc' });
          if (mS?.ok) host.mountStream(`/mail/messages/${ev.b}`, 2, mS.body);
          if (isMobile()) {
            mobileMailPane = 'reader';
            await loadMailMode(false);
            return;
          }
          host.render();
        }
      } else if (ev.kind === 2) { // EVT_FETCH_STREAM
        if (ev.a.startsWith('/site/search?q=')) {
          const q = ev.a.slice('/site/search?q='.length);
          host.swapTarget(0, ev.b || 'results', buildSearchFragment(q));
          host.render();
        } else if (ev.a.startsWith('/mail/search?q=')) {
          const q = ev.a.slice('/mail/search?q='.length);
          host.swapTarget(0, ev.b || 'results', backend.searchFragment(q));
          host.render();
        } else if (ev.a.startsWith('/mail/')) {
          const expect = ev.a.startsWith('/mail/messages/') ? 'doc' : 'shell';
          const st = await backend.getStream(ev.a, { expect });
          if (st?.ok) { host.mountStream(ev.a, st.kind, st.body); host.render(); }
        }
      } else if (ev.kind === 6 && currentMode === 'mail') { // EVT_COMPOSE_SEND
        const newId = backend.addSentMessage(ev.a, ev.b);
        activeFolder = 'sent';
        activeThread = newId;
        host.setParam('folder', 'sent');
        host.setParam('thread', newId);
        const [tS, mS] = await Promise.all([
          backend.getStream('/mail/sent/threads', { expect: 'shell' }),
          backend.getStream(`/mail/messages/${newId}`, { expect: 'doc' }),
        ]);
        if (tS?.ok) host.mountStream('/mail/sent/threads', 1, tS.body);
        if (mS?.ok) host.mountStream(`/mail/messages/${newId}`, 2, mS.body);
        if (isMobile()) {
          mobileMailPane = 'reader';
          await loadMailMode(false);
          return;
        }
        host.render();
      } else if (ev.kind === 7) { // EVT_LINK_CLICK
        const href = ev.a || '';
        if (href.startsWith('/docs/')) {
          const slug = href.slice('/docs/'.length).split('#')[0].split('?')[0];
          if (currentMode !== 'site') {
            currentPage = slug;
            await loadSiteMode(true);
          } else {
            await navigateToPage(slug, true);
          }
        } else if (href.startsWith('#')) {
          host.ex.lv_set_doc_scroll(0);
          host.render();
        } else if (href.startsWith('https://') || href.startsWith('http://')) {
          window.open(href, '_blank', 'noopener,noreferrer');
        }
      }
    }

    function resolveSiteHref(raw) {
      if (!raw) return '';
      if (raw.startsWith('https://') || raw.startsWith('http://') || raw.startsWith('#')) return raw;
      const u = new URL(location.href);
      if (raw.startsWith('/docs/')) {
        const slug = raw.slice('/docs/'.length).split('#')[0].split('?')[0];
        if (slug === 'demo-mail' || slug === 'demo-cap' || slug === 'demo-playground') {
          u.searchParams.delete('page');
          u.searchParams.set('demo', slug.slice(5));
        } else {
          u.searchParams.delete('demo');
          u.searchParams.set('page', slug);
        }
        return u.toString();
      }
      if (raw.startsWith('/mail/messages/')) {
        u.searchParams.set('demo', 'mail');
        u.searchParams.set('thread', raw.slice('/mail/messages/'.length));
        u.searchParams.delete('page');
        return u.toString();
      }
      if (raw.startsWith('/mail/') && raw.endsWith('/threads')) {
        u.searchParams.set('demo', 'mail');
        u.searchParams.set('folder', raw.slice('/mail/'.length, -'/threads'.length));
        u.searchParams.delete('page');
        return u.toString();
      }
      return raw;
    }

    const host = new LexViewHost(canvas, slotLayer, {
      nativeInput,
      resolveHref: resolveSiteHref,
      onToggleSource: () => {
        sourceOpen = !sourceOpen;
        syncControls();
        refreshInspector();
      },
      onEvent: handleHostEvent,
      onTelemetry: (t) => {
        const kb = (host.wasmBytesLen / 1024).toFixed(1);
        telemetryEl.textContent = `${kb} KB wasm · ${t.quadCount}q · ${t.textCount}t · ${t.layoutMs} ms`;
        if (currentMode === 'playground') {
          document.getElementById('pg-stat-layout').textContent = `${t.layoutMs} ms`;
          document.getElementById('pg-stat-quads').textContent = `${t.quadCount} quads`;
          const drops = host.ex ? host.ex.lv_stat(6, 0) : 0;
          const chip = document.getElementById('pg-stat-banned');
          chip.textContent = drops > 0 ? `${drops} banned attrs blocked` : '0 banned attrs';
          chip.className = `pg-chip ${drops > 0 ? 'pg-chip-warn' : 'pg-chip-ok'}`;
        }
      },
    });

    // Wire host chrome controls
    document.querySelectorAll('#mode-seg button').forEach((btn) => {
      btn.addEventListener('click', () => switchMode(btn.dataset.mode, true));
    });
    document.querySelectorAll('#theme-seg button').forEach((btn) => {
      btn.addEventListener('click', () => {
        currentTheme = btn.dataset.theme;
        syncControls();
        host.setTheme(currentTheme);
        host.render();
        pushUrl(true);
      });
    });
    document.querySelectorAll('#mobile-pane-seg button').forEach((btn) => {
      btn.addEventListener('click', () => {
        mobilePane = btn.dataset.pane;
        loadSiteMode(false);
      });
    });
    document.querySelectorAll('#mobile-mail-pane-seg button').forEach((btn) => {
      btn.addEventListener('click', () => {
        if (btn.dataset.pane === mobileMailPane) return;
        mobileMailPane = btn.dataset.pane;
        loadMailMode(false);
      });
    });
    rtlBtn.addEventListener('click', () => {
      currentRtl = !currentRtl;
      syncControls();
      host.setRtl(currentRtl);
      host.render();
      pushUrl(true);
    });
    document.getElementById('scale-dec').addEventListener('click', () => {
      currentScale = Math.max(85, currentScale - 10);
      syncControls();
      host.setReaderScale(currentScale);
      host.render();
      pushUrl(true);
    });
    document.getElementById('scale-inc').addEventListener('click', () => {
      currentScale = Math.min(140, currentScale + 10);
      syncControls();
      host.setReaderScale(currentScale);
      host.render();
      pushUrl(true);
    });
    sourceBtn.addEventListener('click', () => {
      sourceOpen = !sourceOpen;
      syncControls();
      refreshInspector();
    });
    document.getElementById('drw-close').addEventListener('click', () => {
      sourceOpen = false;
      syncControls();
    });
    document.querySelectorAll('#pg-mode-seg button').forEach((btn) => {
      btn.addEventListener('click', () => {
        pgKind = btn.dataset.pg;
        syncControls();
        if (pgKind === 'lexd' && activeDocSrc) pgEditor.value = activeDocSrc;
        else if (pgKind === 'lexsh') pgEditor.value = PLAYGROUND_SAMPLE;
        renderPlayground();
      });
    });
    document.getElementById('pg-load-active').addEventListener('click', () => {
      pgKind = 'lexd';
      syncControls();
      pgEditor.value = activeDocSrc || '';
      renderPlayground();
    });
    pgEditor.addEventListener('input', () => renderPlayground());

    window.addEventListener('resize', () => {
      const nowMobile = isMobile();
      if (nowMobile !== lastIsMobile) {
        lastIsMobile = nowMobile;
        if (currentMode === 'site') { loadSiteMode(false); return; }
        if (currentMode === 'mail') { loadMailMode(false); return; }
        syncControls();
      }
      host.render();
    });

    window.addEventListener('popstate', () => {
      const p = new URLSearchParams(location.search);
      const dm = ['mail', 'cap', 'playground'].includes(p.get('demo')) ? p.get('demo') : 'site';
      const pg = p.get('page') || 'overview';
      const th = ['slate', 'obsidian', 'nordic', 'sepia'].includes(p.get('theme')) ? p.get('theme') : currentTheme;
      currentTheme = th;
      currentPage = pg;
      if (dm === 'site') loadSiteMode(false);
      else switchMode(dm, false);
    });

    window.__lexviewHost = host;
    // Boot LexView WASM + fetch static .lexsh / search index over HTTPS
    window.__lexviewReady = (async () => {
      await host.init('./lexview.wasm');
      [siteShellSrc, navShellSrc, searchIndex] = await Promise.all([
        fetchText('./site.lexsh'),
        fetchText('./nav.lexsh'),
        fetch('./search-index.json').then((r) => r.json()),
      ]);
      await switchMode(currentMode, false);
      const initialScroll = Math.max(0, Number(qp.get('scroll')) || 0);
      if (initialScroll > 0) {
        host.ex.lv_set_doc_scroll(initialScroll);
        host.render();
      }
      pushUrl(true);
      return host.telemetry;
    })();
  </script>
</body>
</html>
"""


def main() -> int:
    ap = argparse.ArgumentParser(description="Build the full 16-page LexView-powered lexell.net site.")
    ap.add_argument("--src", required=True, help="Path to the read-only lexell source repository")
    ap.add_argument("--out", required=True, help="Output directory for the generated LexView site")
    ap.add_argument("--skip-build", action="store_true", help="Skip rebuilding WASM modules")
    args = ap.parse_args()

    script_dir = Path(__file__).resolve().parent
    lexview_dir = script_dir.parent
    web_dir = lexview_dir / "web"
    src_root = Path(args.src).resolve()
    out_dir = Path(args.out).resolve()

    if not (src_root / "README.md").exists():
        print(f"error: --src does not look like lexell repo: {src_root}", file=sys.stderr)
        return 1

    # 1. Rebuild lexview.wasm + .lexw widgets (cap-partition + mermaid)
    if not args.skip_build:
        build_wasm = script_dir / "build_wasm.sh"
        print("==> Rebuilding lexview.wasm, cap-partition.lexw.wasm & mermaid.lexw.wasm...")
        subprocess.run([str(build_wasm), str(lexview_dir / "engine/main.lxl"), "-o", str(web_dir / "lexview.wasm")], check=True)
        subprocess.run([str(build_wasm), str(lexview_dir / "widgets/cap_partition.lxl"), "-o", str(web_dir / "widgets/cap-partition.lexw.wasm")], check=True)
        subprocess.run([str(build_wasm), str(lexview_dir / "widgets/mermaid_widget.lxl"), "-o", str(web_dir / "widgets/mermaid.lexw.wasm")], check=True)

    # 2. Clean and populate output directory
    if out_dir.exists():
        shutil.rmtree(out_dir)
    (out_dir / "docs").mkdir(parents=True, exist_ok=True)
    (out_dir / "media").mkdir(parents=True, exist_ok=True)
    (out_dir / "widgets").mkdir(parents=True, exist_ok=True)
    (out_dir / "demos").mkdir(parents=True, exist_ok=True)

    for fname in ("lexview.wasm", "lexview-host.js", "lexw-runner.js", "demo-backend.js"):
        shutil.copy2(web_dir / fname, out_dir / fname)
    for wf in (web_dir / "widgets").glob("*.wasm"):
        shutil.copy2(wf, out_dir / "widgets" / wf.name)
    for demo_file in (web_dir / "demos").iterdir():
        if demo_file.is_file():
            shutil.copy2(demo_file, out_dir / "demos" / demo_file.name)
    web_media_dir = web_dir / "media"
    if web_media_dir.exists():
        for mf in web_media_dir.iterdir():
            if mf.is_file():
                shutil.copy2(mf, out_dir / "media" / mf.name)

    # 3. Convert all 16 Markdown documents -> docs/<slug>.lexd + copy all media
    doc_map: dict[str, str] = {}
    for slug, rel_md, _title, _cat in DOCS:
        doc_map[rel_md] = slug
        doc_map[Path(rel_md).name] = slug

    assets = AssetManager(src_root, out_dir / "media")
    search_index = []

    print(f"==> Converting {len(DOCS)} Markdown documents into {out_dir / 'docs'}...")
    for slug, rel_md, title, category in DOCS:
        lexd_text, headings, summary = convert_markdown_to_lexd(
            src_root, rel_md, slug, title, category, doc_map, assets
        )
        (out_dir / "docs" / f"{slug}.lexd").write_text(lexd_text, encoding="utf-8")
        search_index.append({
            "slug": slug,
            "title": title,
            "category": category.title(),
            "headings": headings,
            "summary": summary,
        })

    # 4. Write site.lexsh, nav.lexsh, search-index.json, and index.html
    (out_dir / "site.lexsh").write_text(build_site_lexsh(), encoding="utf-8")
    (out_dir / "nav.lexsh").write_text(build_nav_lexsh(), encoding="utf-8")
    (out_dir / "search-index.json").write_text(json.dumps(search_index, indent=2) + "\n", encoding="utf-8")
    (out_dir / "index.html").write_text(build_index_html(), encoding="utf-8")

    # 5. Summary audit
    all_files = sorted(p for p in out_dir.rglob("*") if p.is_file())
    total_bytes = sum(p.stat().st_size for p in all_files)
    doc_count = len(list((out_dir / "docs").glob("*.lexd")))
    media_files = list((out_dir / "media").rglob("*"))
    media_count = sum(1 for p in media_files if p.is_file())
    svg_count = sum(1 for p in media_files if p.is_file() and p.suffix.lower() == ".svg")
    png_count = sum(1 for p in media_files if p.is_file() and p.suffix.lower() == ".png")

    print(f"==> Built LexView site in {out_dir}")
    print(f"    Docs (.lexd):  {doc_count}")
    print(f"    Media assets:  {media_count} ({svg_count} SVG, {png_count} PNG)")
    print(f"    Total files:   {len(all_files)} ({total_bytes / 1024:.1f} KiB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
