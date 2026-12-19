#!/usr/bin/env python3
"""Build a 14-article LexView Wikipedia preview (CC BY-SA 4.0 attributed) using
Wikimedia's public MediaWiki API, custom Wikipedia Light/Dark <Theme> palettes,
self-hosted Serif display <Font>, ::: aside Infobox rails, and internal cross-links."""

from __future__ import annotations

import argparse
import hashlib
import html
import json
import os
import posixpath
import re
import shutil
import struct
import time
import urllib.parse
import urllib.request
from html.parser import HTMLParser
from pathlib import Path

USER_AGENT = "LexViewWikiDemo/1.0 (https://lexell.net; educational LexView compositor preview)"

# (slug, Wikipedia page title, sidebar category, short sidebar label)
ARTICLES: list[tuple[str, str, str, str]] = [
    ("niklaus-wirth", "Niklaus Wirth", "PIONEERS & IDEAS", "Niklaus Wirth"),
    ("wirths-law", "Wirth's law", "PIONEERS & IDEAS", "Wirth's law"),
    ("david-parnas", "David Parnas", "PIONEERS & IDEAS", "David Parnas"),
    ("oberon", "Oberon (programming language)", "THE WIRTH FAMILY", "Oberon (language)"),
    ("oberon-os", "Oberon (operating system)", "THE WIRTH FAMILY", "Oberon (OS)"),
    ("pascal", "Pascal (programming language)", "THE WIRTH FAMILY", "Pascal"),
    ("modula-2", "Modula-2", "THE WIRTH FAMILY", "Modula-2"),
    ("rust", "Rust (programming language)", "SYSTEMS LANGUAGES", "Rust"),
    ("c", "C (programming language)", "SYSTEMS LANGUAGES", "C"),
    ("go", "Go (programming language)", "SYSTEMS LANGUAGES", "Go"),
    ("plan-9", "Plan 9 from Bell Labs", "SYSTEMS & WEB", "Plan 9"),
    ("sqlite", "SQLite", "SYSTEMS & WEB", "SQLite"),
    ("webassembly", "WebAssembly", "SYSTEMS & WEB", "WebAssembly"),
    ("http-3", "HTTP/3", "SYSTEMS & WEB", "HTTP/3"),
]

# Extra alias title mappings -> slug for rich internal cross-linking
TITLE_ALIASES: dict[str, str] = {
    "niklaus_wirth": "niklaus-wirth",
    "wirth's_law": "wirths-law",
    "wirth%27s_law": "wirths-law",
    "david_parnas": "david-parnas",
    "david_l._parnas": "david-parnas",
    "oberon_(programming_language)": "oberon",
    "oberon-2": "oberon",
    "oberon-07": "oberon",
    "oberon_(operating_system)": "oberon-os",
    "eth_oberon": "oberon-os",
    "pascal_(programming_language)": "pascal",
    "modula-2": "modula-2",
    "rust_(programming_language)": "rust",
    "c_(programming_language)": "c",
    "go_(programming_language)": "go",
    "plan_9_from_bell_labs": "plan-9",
    "plan_9": "plan-9",
    "sqlite": "sqlite",
    "webassembly": "webassembly",
    "wasm": "webassembly",
    "http/3": "http-3",
    "http%2f3": "http-3",
}
for _slug, _title, _cat, _lbl in ARTICLES:
    TITLE_ALIASES[_title.replace(" ", "_").lower()] = _slug


def xml_esc(s: str) -> str:
    return (
        s.replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace('"', "&quot;")
    )


def fetch_json(url: str) -> dict:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.loads(resp.read().decode("utf-8"))


def fetch_bytes(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=20) as resp:
        return resp.read()


def clean_text(s: str) -> str:
    # Strip citation brackets like [1], [23], [citation needed], [a]
    s = re.sub(r"\[\s*(?:\d+|[a-z]|citation needed|note \d+|clarification needed)\s*\]", "", s, flags=re.I)
    s = re.sub(r"\s+", " ", s)
    return s.strip()


def resolve_wiki_href(href: str) -> str | None:
    if not href:
        return None
    if href.startswith("#"):
        return None
    if href.startswith("/wiki/"):
        target = href[len("/wiki/"):].split("#", 1)[0]
        if ":" in target:
            # Skip File:, Category:, Help:, Special:, Wikipedia:
            return None
        key = urllib.parse.unquote(target).replace(" ", "_").lower()
        if key in TITLE_ALIASES:
            return f"/wiki/{TITLE_ALIASES[key]}"
        return f"https://en.wikipedia.org/wiki/{target.replace('(', '%28').replace(')', '%29')}"
    if href.startswith(("http://", "https://")):
        return href.replace("(", "%28").replace(")", "%29")
    return None


class WikiHtmlToLexDoc(HTMLParser):
    """Lightweight stdlib HTML -> LexDoc converter tailored for MediaWiki parser output."""

    SKIP_CLASSES = {
        "mw-editsection", "reference", "reflist", "navbox", "vertical-navbox",
        "metadata", "ambox", "mbox-small", "sistersitebox", "hatnote", "shortdescription",
        "toc", "catlinks", "noprint", "mw-empty-elt", "portal", "sidebar",
        "mw-references-wrap", "side-box", "box-More_citations_needed",
    }
    STOP_HEADINGS = {
        "references", "external links", "further reading", "see also", "notes",
        "bibliography", "sources", "citations", "footnotes",
    }

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.blocks: list[str] = []
        self.headings: list[str] = []
        self.infobox_rows: list[tuple[str, str]] = []

        self.skip_depth = 0
        self.stopped = False
        self.in_infobox = 0
        self.in_ib_tr = False
        self.in_ib_th = False
        self.in_ib_td = False
        self.ib_k: list[str] = []
        self.ib_v: list[str] = []

        self.block_tag: str | None = None
        self.block_buf: list[str] = []
        self.in_pre = False
        self.pre_buf: list[str] = []
        self.in_quote = False
        self.in_li = False
        self.list_stack: list[str] = []
        self.link_stack: list[tuple[str | None, list[str]]] = []
        self.bold_depth = 0
        self.italic_depth = 0
        self.code_depth = 0

        # Skip non-infobox tables cleanly
        self.other_table_depth = 0

    def _emit_inline(self, text: str) -> None:
        if self.link_stack:
            self.link_stack[-1][1].append(text)
        else:
            self.block_buf.append(text)

    def _flush_block(self) -> None:
        if not self.block_tag:
            return
        raw = "".join(self.block_buf)
        raw = re.sub(r"\[\s*(?:\d+|[a-z]|citation needed|note \d+)\s*\]", "", raw, flags=re.I)
        raw = re.sub(r"[ \t]+", " ", raw).strip()
        # Clean stray empty parens left by stripped IPA/pronunciation spans
        raw = re.sub(r"\(\s*[;, ]*\s*\)", "", raw)
        raw = re.sub(r"\s+([,.;:])", r"\1", raw).strip()

        tag = self.block_tag
        self.block_tag = None
        self.block_buf = []
        if not raw or len(raw) < 2:
            return

        if tag in ("h2", "h3", "h4"):
            plain = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", raw)
            plain = re.sub(r"[`*_]", "", plain).strip()
            if plain.lower() in self.STOP_HEADINGS:
                self.stopped = True
                return
            lvl = {"h2": "##", "h3": "###", "h4": "####"}[tag]
            self.blocks.append(f"{lvl} {plain}")
            if len(self.headings) < 28:
                self.headings.append(plain)
        elif tag == "li":
            if len(raw) >= 4:
                self.blocks.append(f"- {raw}")
        elif tag == "blockquote":
            self.blocks.append(f"> {raw}")
        elif tag == "p":
            if len(raw) >= 12:
                self.blocks.append(raw)

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if self.stopped:
            return
        attr_map = dict(attrs)
        cls_set = set((attr_map.get("class") or "").split())
        style = (attr_map.get("style") or "").lower()

        if self.skip_depth > 0:
            self.skip_depth += 1
            return

        if tag in ("script", "style", "sup", "figure", "figcaption", "audio", "video", "math") or (
            cls_set & self.SKIP_CLASSES
        ) or "display:none" in style.replace(" ", ""):
            self.skip_depth = 1
            return

        # Infobox capture
        if tag == "table" and ("infobox" in cls_set or any(c.startswith("infobox") for c in cls_set)) and self.in_infobox == 0:
            self.in_infobox = 1
            return
        if self.in_infobox > 0:
            if tag == "table":
                self.in_infobox += 1
            elif self.in_infobox == 1:
                if tag == "tr":
                    self.in_ib_tr = True
                    self.ib_k = []
                    self.ib_v = []
                elif tag == "th" and self.in_ib_tr:
                    self.in_ib_th = True
                elif tag == "td" and self.in_ib_tr:
                    self.in_ib_td = True
                elif tag == "br" and self.in_ib_td:
                    self.ib_v.append(", ")
            return

        # Skip other tables (complex Wikipedia wikitables/navboxes)
        if tag == "table":
            self.other_table_depth += 1
            return
        if self.other_table_depth > 0:
            return

        if tag == "pre":
            self._flush_block()
            self.in_pre = True
            self.pre_buf = []
            return
        if self.in_pre:
            return

        if tag in ("h2", "h3", "h4"):
            self._flush_block()
            self.block_tag = tag
            self.block_buf = []
        elif tag == "p" and self.block_tag is None:
            self.block_tag = "p"
            self.block_buf = []
        elif tag == "blockquote":
            self._flush_block()
            self.block_tag = "blockquote"
            self.block_buf = []
        elif tag in ("ul", "ol"):
            self._flush_block()
            self.list_stack.append(tag)
        elif tag == "li" and self.list_stack:
            self._flush_block()
            self.block_tag = "li"
            self.block_buf = []
        elif tag == "a" and self.block_tag is not None:
            href = resolve_wiki_href(attr_map.get("href") or "")
            self.link_stack.append((href, []))
        elif tag in ("b", "strong") and self.block_tag is not None:
            self.bold_depth += 1
            if self.bold_depth == 1 and self.code_depth == 0:
                self._emit_inline("**")
        elif tag in ("i", "em") and self.block_tag is not None:
            self.italic_depth += 1
            if self.italic_depth == 1 and self.code_depth == 0:
                self._emit_inline("*")
        elif tag == "code" and self.block_tag is not None:
            self.code_depth += 1
            if self.code_depth == 1:
                self._emit_inline("`")

    def handle_endtag(self, tag: str) -> None:
        if self.stopped:
            return
        if self.skip_depth > 0:
            self.skip_depth -= 1
            return

        if self.in_infobox > 0:
            if tag == "table":
                self.in_infobox -= 1
            elif self.in_infobox == 1:
                if tag == "th":
                    self.in_ib_th = False
                elif tag == "td":
                    self.in_ib_td = False
                elif tag == "tr" and self.in_ib_tr:
                    self.in_ib_tr = False
                    k = clean_text(" ".join(self.ib_k))
                    v = clean_text(" ".join(self.ib_v))
                    v = re.sub(r"\s+([,.;:)\]])", r"\1", v)
                    v = re.sub(r"([(\[])\s+", r"\1", v)
                    v = re.sub(r"\s*,\s*,+", ", ", v).strip(" ,;")
                    if k and v and len(k) <= 32 and len(v) <= 120 and len(self.infobox_rows) < 9:
                        self.infobox_rows.append((k, v))
            return

        if self.other_table_depth > 0:
            if tag == "table":
                self.other_table_depth -= 1
            return

        if self.in_pre:
            if tag == "pre":
                code = "".join(self.pre_buf).strip("\n")
                self.in_pre = False
                self.pre_buf = []
                if code and len(code.splitlines()) <= 28:
                    self.blocks.append(f"```\n{code}\n```")
            return

        if tag == "a" and self.link_stack:
            href, buf = self.link_stack.pop()
            lbl = "".join(buf).strip()
            if lbl:
                if href and self.block_tag not in ("h2", "h3", "h4"):
                    # Avoid nested markdown brackets
                    safe_lbl = lbl.replace("[", "(").replace("]", ")")
                    self._emit_inline(f"[{safe_lbl}]({href})")
                else:
                    self._emit_inline(lbl)
        elif tag in ("b", "strong") and self.bold_depth > 0:
            if self.bold_depth == 1 and self.code_depth == 0:
                self._emit_inline("**")
            self.bold_depth -= 1
        elif tag in ("i", "em") and self.italic_depth > 0:
            if self.italic_depth == 1 and self.code_depth == 0:
                self._emit_inline("*")
            self.italic_depth -= 1
        elif tag == "code" and self.code_depth > 0:
            if self.code_depth == 1:
                self._emit_inline("`")
            self.code_depth -= 1
        elif tag in ("h2", "h3", "h4", "p", "blockquote", "li") and self.block_tag == tag:
            self._flush_block()
        elif tag in ("ul", "ol") and self.list_stack:
            self._flush_block()
            self.list_stack.pop()

    def handle_data(self, data: str) -> None:
        if self.stopped or self.skip_depth > 0 or self.other_table_depth > 0:
            return
        if self.in_infobox > 0:
            if self.in_infobox == 1:
                if self.in_ib_th:
                    self.ib_k.append(data)
                elif self.in_ib_td:
                    self.ib_v.append(data)
            return
        if self.in_pre:
            self.pre_buf.append(data)
            return
        if self.block_tag is not None:
            self._emit_inline(data)


def fetch_article(slug: str, title: str, cat: str, media_dir: Path) -> dict:
    q_title = urllib.parse.quote(title)
    parse_url = (
        f"https://en.wikipedia.org/w/api.php?action=parse&page={q_title}"
        f"&prop=text|displaytitle|revid&redirects=1&format=json&formatversion=2"
    )
    pdata = fetch_json(parse_url)["parse"]
    real_title = re.sub(r"<[^>]+>", "", pdata.get("displaytitle") or pdata.get("title") or title)
    real_title = html.unescape(real_title).strip()
    revid = pdata.get("revid", 0)
    raw_html = pdata.get("text", "")

    # Also fetch lead thumbnail + image license metadata via MediaWiki query API
    img_url = None
    img_w = 0
    img_h = 0
    img_credit = ""
    try:
        q_url = (
            f"https://en.wikipedia.org/w/api.php?action=query&titles={q_title}"
            f"&prop=pageimages|info&inprop=url&piprop=thumbnail|name&pithumbsize=640&redirects=1&format=json&formatversion=2"
        )
        qpage = fetch_json(q_url)["query"]["pages"][0]
        fullurl = qpage.get("fullurl") or f"https://en.wikipedia.org/wiki/{urllib.parse.quote(title.replace(' ', '_'))}"
        thumb = qpage.get("thumbnail")
        pageimage = qpage.get("pageimage")
        if thumb and thumb.get("source"):
            src_u = thumb["source"]
            ext = Path(urllib.parse.urlparse(src_u).path).suffix.lower()
            if ext not in (".png", ".jpg", ".jpeg", ".webp", ".svg"):
                ext = ".png"
            # Wikimedia thumbnails for SVGs are PNGs
            if ".svg." in src_u.lower() and ext == ".svg":
                ext = ".png"
            raw_img = fetch_bytes(src_u)
            out_name = f"{slug}{ext}"
            (media_dir / out_name).write_bytes(raw_img)
            img_url = f"./media/{out_name}"
            img_w = int(thumb.get("width") or 640)
            img_h = int(thumb.get("height") or 420)
            if pageimage:
                img_credit = f"Wikimedia Commons (`File:{pageimage}`)"
    except Exception:
        fullurl = f"https://en.wikipedia.org/wiki/{urllib.parse.quote(title.replace(' ', '_'))}"

    parser = WikiHtmlToLexDoc()
    parser.feed(raw_html)
    parser._flush_block()

    # Keep article rich yet concise (~45 blocks max so pages are snappy & pleasant to read)
    blocks = parser.blocks[:55]

    lines: list[str] = [
        "---",
        f"title: {real_title}",
        f"published: Wikipedia · rev {revid}",
        f"tags: [{cat.title()}, CC BY-SA 4.0]",
        "---",
        "",
        f"# {real_title}",
        "",
    ]

    # Insert Wikipedia Infobox as a native LexDoc ::: aside margin rail!
    if parser.infobox_rows:
        safe_title = real_title.replace('"', "'")
        lines.append(f'::: aside "{safe_title}"')
        for k, v in parser.infobox_rows:
            lines.append(f"- **{k}:** {v}")
        lines.append(":::")
        lines.append("")

    # Lead paragraph(s) first, then lead Wikimedia image cleanly framed
    lead_emitted = False
    for b in blocks:
        lines.append(b)
        lines.append("")
        if not lead_emitted and not b.startswith(("#", "-", ">", "`")):
            lead_emitted = True
            if img_url and img_w > 0 and img_h > 0:
                is_logo = img_url.endswith(".png") and abs(img_w - img_h) <= int(max(img_w, img_h) * 0.35)
                maxw = min(img_w, 210 if is_logo else (320 if img_h > img_w else 380))
                lines.append(f'![image aspect={img_w}:{img_h} maxw={maxw} alt="{real_title}"]({img_url})')
                lines.append("")

    lines.append("---")
    lines.append("")
    lines.append("## Source & License")
    lines.append("")
    credit_note = f" Lead illustration via {img_credit}." if img_credit else ""
    lines.append(
        f"Adapted from the Wikipedia article [{real_title}]({fullurl}) (revision `{revid}`), "
        f"available under the [Creative Commons Attribution-ShareAlike 4.0 License](https://creativecommons.org/licenses/by-sa/4.0/).{credit_note} "
        f"Rendered directly from script-free `text/lex-doc` inside WebGL2 by `lexview.wasm`."
    )
    lines.append("")

    summary = ""
    for b in blocks:
        if not b.startswith(("#", "-", ">", "`")) and len(b) > 40:
            plain = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", b)
            plain = re.sub(r"[`*_]", "", plain).strip()
            summary = plain[:220]
            break

    return {
        "slug": slug,
        "title": real_title,
        "category": cat,
        "headings": parser.headings,
        "summary": summary,
        "source_url": fullurl,
        "revid": revid,
        "lexd": "\n".join(lines),
        "has_image": bool(img_url),
    }


def build_nav_lexsh() -> str:
    lines = ['<Scroll id="nav-scroll" w="grow" h="grow" pad="3" gap="1">']
    groups: list[tuple[str, list[tuple[str, str]]]] = []
    by_cat: dict[str, list[tuple[str, str]]] = {}
    for slug, _title, cat, label in ARTICLES:
        if cat not in by_cat:
            by_cat[cat] = []
            groups.append((cat, by_cat[cat]))
        by_cat[cat].append((slug, label))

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

    lines.append('</Scroll>')
    return "\n".join(lines) + "\n"


def build_site_lexsh(font_sha256: str) -> str:
    quick_items = []
    for slug, title, cat, _lbl in ARTICLES[:7]:
        quick_items.append(
            f'        <Item id="{slug}" pad="2 3">\n'
            f'          <Col gap="1">\n'
            f'            <Text weight="semibold" size="sm">{xml_esc(title)}</Text>\n'
            f'            <Text size="xs" color="text-muted">{xml_esc(cat.title())}</Text>\n'
            f'          </Col>\n'
            f'        </Item>'
        )
    quick_xml = "\n".join(quick_items)
    return f"""<Shell dir="col" w="grow" h="grow" theme="auto">
  <Theme name="wiki-light" label="Light" scheme="light" bg="#ffffff" surface="#f8f9fa" surface_raised="#ffffff" text="#202122" text_muted="#54595d" accent="#3366cc" border_subtle="#eaecf0" border_strong="#a2a9b1" />
  <Theme name="wiki-dark" label="Dark" scheme="dark" bg="#101418" surface="#1a1f24" surface_raised="#20262d" text="#eaecf0" text_muted="#a2a9b1" accent="#6b9eff" border_subtle="#2b323a" border_strong="#54595d" />
  <Font role="display" name="Wiki Serif" src="./fonts/wiki-serif-bold.woff2" weight="700" integrity="sha256-{font_sha256}" />
  <Param name="page" value="niklaus-wirth" url="query" history="push" />
  <Param name="search_open" value="false" />

  <Row h="fixed(50)" pad="0 4" gap="3" align="center" bg="surface-raised" border_b="subtle">
    <Text font="display" weight="bold" size="lg">LexWiki</Text>
    <Badge label="Wikipedia · CC BY-SA 4.0" />

    <Input id="q" w="fixed(320)" placeholder="Search 14 encyclopedia articles... ( / )"
           on:focus="set(search_open = true)"
           trigger="input delay:120ms" concurrency="latest"
           get="/wiki/search?q={{q}}" target="#results" swap="replace" />

    <Spacer w="grow(1)" />
    <Button id="btn-wp" variant="ghost" label="Wikipedia.org" navigate="https://en.wikipedia.org/wiki/Main_Page" />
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
    <Viewport w="fixed(240)" resize="end(190..340)" h="grow" bg="surface" border_end="subtle">
      <Mount module="nav" src="/wiki/nav.lexsh" defer="eager"
             bind:active="{{page}}" on:select="set(page = event.id)" />
    </Viewport>

    <Viewport w="grow(1)" h="grow" bg="bg">
      <Mount slot="reader" src="/wiki/docs/{{page}}.lexd" defer="eager" expect="doc" />
    </Viewport>
  </Row>
</Shell>
"""


def build_index_html(font_sha256: str) -> str:
    return rf"""<!doctype html>
<html lang="en" data-theme="wiki-light">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<meta name="robots" content="noindex, nofollow, noarchive" />
<title>LexWiki — Wikipedia in LexView (WebGL2 + WASM)</title>
<style>
  :root {{
    --bar-bg: #f8f9fa; --bar-border: #eaecf0; --bar-text: #202122; --bar-muted: #54595d;
    --btn-bg: #ffffff; --btn-active: #3366cc; --btn-active-text: #ffffff;
    --panel-bg: #f8f9fa; --code-bg: #f1f3f5; --slot-accent: #3366cc;
  }}
  * {{ box-sizing: border-box; margin: 0; padding: 0; }}
  html, body {{
    width: 100%; height: 100%; height: 100dvh; overflow: hidden;
    font-family: Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
    background: var(--bar-bg); color: var(--bar-text);
  }}
  body {{ display: flex; flex-direction: column; }}
  #host-bar {{
    min-height: 36px; display: flex; align-items: center; gap: 6px; padding: 4px 10px;
    background: var(--bar-bg); border-bottom: 1px solid var(--bar-border);
    font-size: 11.5px; user-select: none; overflow-x: auto; flex-shrink: 0;
    scrollbar-width: none;
  }}
  #host-bar::-webkit-scrollbar {{ display: none; }}
  .brand {{ font-weight: 700; display: flex; align-items: center; gap: 6px; margin-right: 4px; flex-shrink: 0; }}
  .brand-dot {{ width: 7px; height: 7px; border-radius: 50%; background: var(--slot-accent); }}
  .seg {{ display: flex; gap: 2px; background: rgba(128,128,128,0.12); padding: 2px; border-radius: 6px; flex-shrink: 0; }}
  .seg button, .pill-btn {{
    border: none; background: transparent; color: var(--bar-muted);
    padding: 3px 8px; border-radius: 4px; font-size: 11px; font-weight: 600; cursor: pointer; white-space: nowrap;
  }}
  .seg button.active, .pill-btn.active {{ background: var(--btn-active); color: var(--btn-active-text); }}
  .seg button:hover:not(.active), .pill-btn:hover:not(.active) {{ color: var(--bar-text); }}
  .pill-btn {{ border: 1px solid var(--bar-border); background: var(--btn-bg); color: var(--bar-text); border-radius: 5px; flex-shrink: 0; }}
  .scale-group {{ display: flex; align-items: center; gap: 2px; flex-shrink: 0; }}
  .scale-group button {{
    border: 1px solid var(--bar-border); background: var(--btn-bg); color: var(--bar-text);
    padding: 3px 6px; border-radius: 4px; font-size: 10.5px; font-weight: 600; cursor: pointer;
  }}
  .scale-val {{ min-width: 30px; text-align: center; color: var(--bar-muted); font-variant-numeric: tabular-nums; font-size: 10.5px; }}
  .spacer {{ flex: 1; min-width: 2px; }}
  #telemetry {{
    font-family: ui-monospace, "SFMono-Regular", Menlo, Consolas, monospace;
    font-size: 10px; color: var(--bar-muted); background: rgba(128,128,128,0.10);
    border: 1px solid var(--bar-border); padding: 3px 7px; border-radius: 999px; white-space: nowrap; flex-shrink: 0;
  }}
  @media (max-width: 960px) {{ #telemetry {{ display: none; }} }}
  #mobile-bar {{
    display: none; align-items: center; gap: 6px; padding: 6px 8px;
    background: var(--panel-bg); border-bottom: 1px solid var(--bar-border); flex-shrink: 0;
  }}
  #mobile-bar .seg {{ width: 100%; }}
  #mobile-bar .seg button {{ flex: 1; padding: 6px 8px; font-size: 12px; }}
  body.mobile-wiki #mobile-bar {{ display: flex; }}
  #stage {{ position: relative; flex: 1; min-width: 0; min-height: 0; height: 100%; overflow: hidden; }}
  #surface {{ display: block; width: 100%; height: 100%; touch-action: none; }}
  #slot-layer {{ position: absolute; inset: 0; pointer-events: none; overflow: hidden; }}
  #lv-native-input {{
    display: none; position: absolute; z-index: 20;
    background: transparent; border: none; outline: none;
    color: transparent; caret-color: var(--slot-accent);
    padding: 0 12px; font-size: 13.5px;
    font-family: Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
  }}
  #source-drawer {{
    display: none; position: fixed; top: 36px; right: 0; bottom: 0;
    width: min(640px, 56vw); min-width: 340px; z-index: 40;
    background: var(--panel-bg); border-left: 1px solid var(--bar-border);
    box-shadow: -12px 0 36px rgba(0,0,0,0.32); flex-direction: column; overflow: hidden;
  }}
  #source-drawer.open {{ display: flex; }}
  .drw-head {{
    display: flex; align-items: center; justify-content: space-between; gap: 8px;
    padding: 9px 14px; background: var(--bar-bg); border-bottom: 1px solid var(--bar-border);
  }}
  .drw-title {{ font-size: 12.5px; font-weight: 700; display: flex; align-items: center; gap: 8px; }}
  .drw-body {{ flex: 1; overflow-y: auto; padding: 8px 12px; display: flex; flex-direction: column; gap: 8px; }}
  .drw-card {{
    background: var(--code-bg); border: 1px solid var(--bar-border); border-radius: 8px;
    display: flex; flex-direction: column; overflow: hidden;
  }}
  .drw-card-h {{
    display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap;
    padding: 5px 10px; background: rgba(128,128,128,0.08); border-bottom: 1px solid var(--bar-border);
    font-size: 11px; font-weight: 700; color: var(--bar-text);
  }}
  .drw-pre {{
    margin: 0; padding: 7px 10px; font-size: 10.5px; line-height: 1.42;
    font-family: ui-monospace, "JetBrains Mono", "SFMono-Regular", Menlo, Consolas, monospace;
    color: var(--bar-text); overflow: auto; max-height: 220px; white-space: pre;
  }}
  @media (max-width: 768px) {{
    #host-bar {{ flex-wrap: wrap; padding: 5px 6px; }}
    .brand, .scale-val, #source-btn .lbl-full {{ display: none; }}
    #source-drawer {{ top: 0; left: 0; right: 0; bottom: 0; width: 100%; min-width: 0; border-left: none; }}
  }}
</style>
</head>
<body>
  <header id="host-bar">
    <div class="brand"><span class="brand-dot"></span>LexWiki</div>
    <div class="seg" id="theme-seg">
      <button data-theme="auto" class="active">Auto</button>
      <button data-theme="wiki-light">Light</button>
      <button data-theme="wiki-dark">Dark</button>
    </div>
    <button class="pill-btn" id="rtl-btn" title="Mirror logical layout (LTR / RTL)">LTR</button>
    <div class="scale-group">
      <button id="scale-dec" title="Smaller text">A−</button>
      <span class="scale-val" id="scale-val">100%</span>
      <button id="scale-inc" title="Larger text">A+</button>
    </div>
    <button class="pill-btn" id="find-btn" title="Find in article (Ctrl+F)">Find</button>
    <button class="pill-btn" id="source-btn" title="View Source / Binary TLV (Ctrl+U)"><span class="lbl-full">View Source / </span>TLV</button>
    <div class="spacer"></div>
    <div id="telemetry">loading lexview.wasm…</div>
  </header>

  <div id="mobile-bar" aria-label="Mobile Navigation">
    <div class="seg" id="mobile-pane-seg">
      <button data-pane="nav">Articles (14)</button>
      <button data-pane="reader" class="active">Article</button>
    </div>
  </div>

  <main id="stage">
    <canvas id="surface"></canvas>
    <div id="slot-layer"></div>
    <input id="lv-native-input" type="text" autocomplete="off" spellcheck="false" />
  </main>

  <aside id="source-drawer" aria-label="View Source and Binary TLV Inspector">
    <div class="drw-head">
      <div class="drw-title"><span>View Source / Binary TLV</span></div>
      <button class="pill-btn" id="drw-close">Close ✕</button>
    </div>
    <div class="drw-body">
      <div class="drw-card">
        <div class="drw-card-h"><span id="drw-src-title">Active Article (.lexd)</span><span>text/lex-doc</span></div>
        <pre class="drw-pre" id="drw-src-pre"></pre>
      </div>
      <div class="drw-card">
        <div class="drw-card-h"><span>Decoded Shell (1-to-1 LVT1 TLV)</span><span id="drw-tlv-meta">0 B</span></div>
        <pre class="drw-pre" id="drw-dec-pre"></pre>
      </div>
    </div>
  </aside>

  <script type="module">
    import {{ LexViewHost }} from './lexview-host.js';

    const FONT_SHA = '{font_sha256}';
    const qp = new URLSearchParams(location.search);
    let currentPage = qp.get('page') || 'niklaus-wirth';
    let currentTheme = qp.get('theme') || 'auto';
    let currentScale = Math.max(85, Math.min(140, Number(qp.get('scale')) || 100));
    let currentRtl = qp.get('rtl') === '1';
    let mobilePane = qp.get('pane') === 'nav' ? 'nav' : 'reader';
    let sourceOpen = qp.get('source') === '1';
    let lastIsMobile = window.innerWidth <= 768;

    const canvas = document.getElementById('surface');
    const slotLayer = document.getElementById('slot-layer');
    const nativeInput = document.getElementById('lv-native-input');
    const telemetryEl = document.getElementById('telemetry');
    const scaleValEl = document.getElementById('scale-val');
    const rtlBtn = document.getElementById('rtl-btn');
    const sourceBtn = document.getElementById('source-btn');
    const sourceDrawer = document.getElementById('source-drawer');

    const docCache = new Map();
    let siteShellSrc = '', navShellSrc = '', searchIndex = [], activeDocSrc = '', activeShellSrc = '';

    function isMobile() {{ return window.innerWidth <= 768; }}
    function xmlEsc(s) {{ return String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;'); }}
    async function fetchText(u) {{ const r = await fetch(u); if (!r.ok) throw new Error(r.status); return r.text(); }}
    async function loadDocText(slug) {{
      if (docCache.has(slug)) return docCache.get(slug);
      try {{
        const t = await fetchText(`./docs/${{slug}}.lexd`);
        if (docCache.size >= 3) docCache.delete(docCache.keys().next().value);
        docCache.set(slug, t);
        return t;
      }} catch {{
        return fetchText('./docs/niklaus-wirth.lexd');
      }}
    }}

    function buildSearchFragment(query) {{
      const q = (query || '').trim().toLowerCase();
      const hits = [];
      for (const e of searchIndex) {{
        if (!q) {{ hits.push({{ slug: e.slug, title: e.title, sub: e.category }}); continue; }}
        const mh = (e.headings || []).find((h) => h.toLowerCase().includes(q));
        if (e.title.toLowerCase().includes(q) || e.slug.includes(q) || mh || (e.summary || '').toLowerCase().includes(q)) {{
          hits.push({{ slug: e.slug, title: e.title, sub: mh ? `${{e.category}} · § ${{mh}}` : e.category }});
        }}
      }}
      const top = hits.slice(0, 8);
      if (!top.length) return `<Col gap="1" pad="2"><Text size="sm" color="text-muted">No matching articles</Text></Col>`;
      return `<Col gap="1">\n${{top.map((h) => `<Item id="${{xmlEsc(h.slug)}}" pad="2 3"><Col gap="1"><Text weight="semibold" size="sm">${{xmlEsc(h.title)}}</Text><Text size="xs" color="text-muted">${{xmlEsc(h.sub)}}</Text></Col></Item>`).join('\n')}}\n</Col>`;
    }}

    function buildMobileShell(pane, page) {{
      const mountXml = pane === 'nav'
        ? `<Viewport w="grow(1)" h="grow" bg="surface"><Mount module="nav" src="/wiki/nav.lexsh" defer="eager" bind:active="{{page}}" on:select="set(page = event.id)" /></Viewport>`
        : `<Viewport w="grow(1)" h="grow" bg="bg"><Mount slot="reader" src="/wiki/docs/{{page}}.lexd" defer="eager" expect="doc" /></Viewport>`;
      return `<Shell dir="col" w="grow" h="grow" theme="${{xmlEsc(currentTheme)}}">
  <Theme name="wiki-light" label="Light" scheme="light" bg="#ffffff" surface="#f8f9fa" surface_raised="#ffffff" text="#202122" text_muted="#54595d" accent="#3366cc" border_subtle="#eaecf0" border_strong="#a2a9b1" />
  <Theme name="wiki-dark" label="Dark" scheme="dark" bg="#101418" surface="#1a1f24" surface_raised="#20262d" text="#eaecf0" text_muted="#a2a9b1" accent="#6b9eff" border_subtle="#2b323a" border_strong="#54595d" />
  <Font role="display" name="Wiki Serif" src="./fonts/wiki-serif-bold.woff2" weight="700" integrity="sha256-${{FONT_SHA}}" />
  <Param name="page" value="${{xmlEsc(page)}}" url="query" history="push" />
  <Param name="search_open" value="false" />
  <Row h="fixed(44)" pad="0 3" gap="2" align="center" bg="surface-raised" border_b="subtle">
    <Text font="display" weight="bold" size="md">LexWiki</Text>
    <Input id="q" w="grow(1)" placeholder="Search articles..."
           on:focus="set(search_open = true)" trigger="input delay:120ms" concurrency="latest"
           get="/wiki/search?q={{q}}" target="#results" swap="replace" />
  </Row>
  <Popover id="search_popover" open="{{search_open}}" anchor="q" align="bottom-start" w="match-anchor" dismiss="light">
    <Scroll id="results" h="fit(0..280)" arrow_nav="vertical" on:pick="set(page = event.id); set(search_open = false)">
      ${{buildSearchFragment('')}}
    </Scroll>
  </Popover>
  <Row w="grow" h="grow(1)">${{mountXml}}</Row>
</Shell>`;
    }}

    function applyThemeVars() {{
      const th = host.ex ? host.getActiveTheme() : null;
      if (!th) return;
      const r = document.documentElement;
      r.dataset.theme = th.name;
      r.style.setProperty('--bar-bg', th.surface);
      r.style.setProperty('--bar-border', th.border);
      r.style.setProperty('--bar-text', th.text);
      r.style.setProperty('--bar-muted', th.textMuted);
      r.style.setProperty('--btn-bg', th.surfaceRaised);
      r.style.setProperty('--btn-active', th.accent);
      r.style.setProperty('--btn-active-text', th.accentText);
      r.style.setProperty('--panel-bg', th.surface);
      r.style.setProperty('--code-bg', th.codeBg);
      r.style.setProperty('--slot-accent', th.accent);
    }}

    function syncControls() {{
      document.querySelectorAll('#theme-seg button').forEach((b) => b.classList.toggle('active', b.dataset.theme === currentTheme));
      document.querySelectorAll('#mobile-pane-seg button').forEach((b) => b.classList.toggle('active', b.dataset.pane === mobilePane));
      document.body.classList.toggle('mobile-wiki', isMobile());
      rtlBtn.textContent = currentRtl ? 'RTL' : 'LTR';
      rtlBtn.classList.toggle('active', currentRtl);
      scaleValEl.textContent = `${{currentScale}}%`;
      sourceBtn.classList.toggle('active', sourceOpen);
      sourceDrawer.classList.toggle('open', sourceOpen);
      applyThemeVars();
    }}

    function pushUrl(replace = false) {{
      const u = new URL(location.href);
      u.searchParams.set('page', currentPage);
      if (currentTheme !== 'auto') u.searchParams.set('theme', currentTheme); else u.searchParams.delete('theme');
      if (replace) history.replaceState({{ page: currentPage }}, '', u.toString());
      else history.pushState({{ page: currentPage }}, '', u.toString());
    }}

    function refreshInspector() {{
      if (!sourceOpen || !host.ex) return;
      document.getElementById('drw-src-title').textContent = `Active Article (/wiki/docs/${{currentPage}}.lexd)`;
      document.getElementById('drw-src-pre').textContent = activeDocSrc.slice(0, 12000);
      const len1 = host.withWasmStr(activeShellSrc, (p, n) => host.ex.lv_encode_tlv(p, n));
      const ptr1 = host.ex.lv_tlv_buf_ptr() >>> 0;
      const bytes1 = len1 > 0 ? new Uint8Array(host.memory.buffer.slice(ptr1, ptr1 + len1)) : new Uint8Array(0);
      const p = host.ex.wasm_alloc(Math.max(1, bytes1.length));
      if (bytes1.length) new Uint8Array(host.memory.buffer, p >>> 0, bytes1.length).set(bytes1);
      const decLen = host.ex.lv_decode_tlv_to_text(p, bytes1.length);
      host.ex.wasm_free(p);
      document.getElementById('drw-tlv-meta').textContent = `${{bytes1.length}} B LVT1`;
      document.getElementById('drw-dec-pre').textContent = decLen > 0 ? host.readStr(host.ex.lv_tlv_text_ptr() >>> 0, decLen) : '';
    }}

    async function navigateToPage(slug, push = true) {{
      const valid = searchIndex.some((d) => d.slug === slug);
      currentPage = valid ? slug : 'niklaus-wirth';
      const entry = searchIndex.find((d) => d.slug === currentPage);
      document.title = entry ? `${{entry.title}} — LexWiki (LexView)` : 'LexWiki — Wikipedia in LexView';
      activeDocSrc = await loadDocText(currentPage);
      host.mountStream(`/wiki/docs/${{currentPage}}.lexd`, 2, activeDocSrc);
      host.setParam('page', currentPage);
      host.ex.lv_set_doc_scroll(0);
      if (push) pushUrl(false);
      if (isMobile() && mobilePane !== 'reader') {{
        mobilePane = 'reader';
        await loadWorkspace(false);
        return;
      }}
      host.render();
      refreshInspector();
    }}

    async function loadWorkspace(push = false) {{
      activeShellSrc = isMobile() ? buildMobileShell(mobilePane, currentPage) : siteShellSrc;
      host.loadShell(activeShellSrc);
      host.setParam('page', currentPage);
      host.mountStream('/wiki/nav.lexsh', 1, navShellSrc);
      activeDocSrc = await loadDocText(currentPage);
      host.mountStream(`/wiki/docs/${{currentPage}}.lexd`, 2, activeDocSrc);
      const entry = searchIndex.find((d) => d.slug === currentPage);
      document.title = entry ? `${{entry.title}} — LexWiki (LexView)` : 'LexWiki — Wikipedia in LexView';
      host.setTheme(currentTheme);
      host.setRtl(currentRtl);
      host.setReaderScale(currentScale);
      syncControls();
      if (push) pushUrl(true);
      host.resize(true);
      host.render();
      refreshInspector();
    }}

    const host = new LexViewHost(canvas, slotLayer, {{
      nativeInput,
      resolveHref(href) {{
        if (!href) return '';
        if (href.startsWith('/wiki/')) {{
          const slug = href.slice('/wiki/'.length).split('#')[0];
          const u = new URL(location.href);
          u.searchParams.set('page', slug);
          return u.pathname + u.search;
        }}
        return href;
      }},
      onToggleSource() {{ sourceOpen = !sourceOpen; syncControls(); refreshInspector(); }},
      onTelemetry(t) {{
        const wasmKB = (host.wasmBytesLen / 1024).toFixed(1);
        telemetryEl.textContent = `${{wasmKB}} KB wasm · ${{t.quadCount}}q · ${{t.textCount}}t · ${{(t.layoutMs + t.renderMs).toFixed(1)}} ms`;
      }},
      async onEvent(ev) {{
        if (ev.kind === 1 && ev.a === 'page') {{
          await navigateToPage(ev.b, true);
        }} else if (ev.kind === 2 && ev.a.startsWith('/wiki/search')) {{
          const q = new URL(ev.a, location.origin).searchParams.get('q') || '';
          host.swapTarget(0, '#results', buildSearchFragment(q));
          host.render();
        }} else if (ev.kind === 7 && ev.a) {{
          if (ev.a.startsWith('/wiki/')) {{
            const slug = ev.a.slice('/wiki/'.length).split('#')[0];
            await navigateToPage(slug, true);
          }} else if (/^https?:\/\//i.test(ev.a)) {{
            window.open(ev.a, '_blank', 'noopener,noreferrer');
          }}
        }}
      }},
    }});
    window.__lexviewHost = host;

    document.getElementById('theme-seg').addEventListener('click', (e) => {{
      const btn = e.target.closest('button[data-theme]');
      if (!btn) return;
      currentTheme = btn.dataset.theme;
      host.setTheme(currentTheme);
      syncControls();
      pushUrl(true);
      host.render();
    }});
    document.getElementById('mobile-pane-seg').addEventListener('click', (e) => {{
      const btn = e.target.closest('button[data-pane]');
      if (!btn || btn.dataset.pane === mobilePane) return;
      mobilePane = btn.dataset.pane;
      loadWorkspace(false);
    }});
    rtlBtn.addEventListener('click', () => {{ currentRtl = !currentRtl; host.setRtl(currentRtl); syncControls(); host.render(); }});
    document.getElementById('scale-dec').addEventListener('click', () => {{ currentScale = Math.max(85, currentScale - 10); host.setReaderScale(currentScale); syncControls(); host.render(); }});
    document.getElementById('scale-inc').addEventListener('click', () => {{ currentScale = Math.min(140, currentScale + 10); host.setReaderScale(currentScale); syncControls(); host.render(); }});
    document.getElementById('find-btn').addEventListener('click', () => host.find?.open());
    sourceBtn.addEventListener('click', () => {{ sourceOpen = !sourceOpen; syncControls(); refreshInspector(); }});
    document.getElementById('drw-close').addEventListener('click', () => {{ sourceOpen = false; syncControls(); }});
    window.addEventListener('resize', () => {{
      const m = isMobile();
      if (m !== lastIsMobile) {{ lastIsMobile = m; loadWorkspace(false); }}
    }});
    window.addEventListener('popstate', () => {{
      const p = new URLSearchParams(location.search).get('page') || 'niklaus-wirth';
      navigateToPage(p, false);
    }});

    await host.init('./lexview.wasm');
    [siteShellSrc, navShellSrc, searchIndex] = await Promise.all([
      fetchText('./site.lexsh'),
      fetchText('./nav.lexsh'),
      fetch('./search-index.json').then((r) => r.json()),
    ]);
    await loadWorkspace(true);
  </script>
</body>
</html>
"""


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True, help="Output directory for LexWiki preview")
    ap.add_argument("--web", default="", help="Path to lexview/web runtime directory")
    ap.add_argument("--font", default="/home/chris/Work/postmark/web/fonts/postmark-serif-bold.woff2", help="Path to serif display woff2 font")
    ap.add_argument("--html-only", action="store_true", help="Only regenerate HTML/LexShell without re-fetching Wikipedia")
    args = ap.parse_args()

    repo_root = Path(__file__).resolve().parents[2]
    web_dir = Path(args.web) if args.web else (repo_root / "lexview" / "web")
    out_dir = Path(args.out)
    docs_dir = out_dir / "docs"
    media_dir = out_dir / "media"
    fonts_dir = out_dir / "fonts"
    for d in (out_dir, docs_dir, media_dir, fonts_dir):
        d.mkdir(parents=True, exist_ok=True)

    # Copy LexView runtime
    for f in ("lexview.wasm", "lexview-host.js", "lexw-runner.js"):
        shutil.copy2(web_dir / f, out_dir / f)

    # Copy self-hosted Wikipedia Serif display font + compute integrity SHA-256
    font_src = Path(args.font)
    font_dst = fonts_dir / "wiki-serif-bold.woff2"
    shutil.copy2(font_src, font_dst)
    font_sha256 = hashlib.sha256(font_dst.read_bytes()).hexdigest()

    if not args.html_only:
        # Fetch and convert all 14 Wikipedia articles politely
        search_index: list[dict] = []
        img_count = 0
        for idx, (slug, title, cat, _lbl) in enumerate(ARTICLES):
            print(f"  [{idx+1:2d}/{len(ARTICLES)}] Fetching Wikipedia: {title} ...")
            art = fetch_article(slug, title, cat, media_dir)
            (docs_dir / f"{slug}.lexd").write_text(art["lexd"], encoding="utf-8")
            if art["has_image"]:
                img_count += 1
            search_index.append({
                "slug": art["slug"],
                "title": art["title"],
                "category": art["category"],
                "headings": art["headings"],
                "summary": art["summary"],
                "source_url": art["source_url"],
                "revid": art["revid"],
            })
            time.sleep(0.2)
        (out_dir / "search-index.json").write_text(json.dumps(search_index, indent=2), encoding="utf-8")

    (out_dir / "nav.lexsh").write_text(build_nav_lexsh(), encoding="utf-8")
    (out_dir / "site.lexsh").write_text(build_site_lexsh(font_sha256), encoding="utf-8")
    (out_dir / "index.html").write_text(build_index_html(font_sha256), encoding="utf-8")
    print(f"==> Built LexWiki in {out_dir} (font sha256-{font_sha256[:12]}...)")


if __name__ == "__main__":
    main()
