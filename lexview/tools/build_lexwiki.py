#!/usr/bin/env python3
"""Build LexWiki: a deep, sidebar-free LexView Wikipedia reader.

Fetches 14 seed Wikipedia articles at full depth plus every linked mainspace
Wikipedia article from those 14 seed pages (depth-1 link graph), resolves all
redirects and cross-links across the entire downloaded corpus, preserves
infoboxes as native LexDoc `::: aside` rails, converts simple wikitables into
GFM pipe tables, and emits a clean sidebar-free Vector 2022 LexView site.

All Wikipedia prose is CC BY-SA 4.0 with per-article source links, revision IDs,
and Wikimedia Commons image credits.
"""

from __future__ import annotations

import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor, as_completed
import hashlib
import html
from html.parser import HTMLParser
import json
from pathlib import Path
import random
import re
import shutil
import threading
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request

UA = "LexWikiPreview/0.2 (https://lexell.net; LexView research demo; polite cached crawler)"

# 14 seed articles (Chris's inspirations)
SEED_ARTICLES: list[tuple[str, str, str, str]] = [
    ("niklaus-wirth", "Niklaus Wirth", "Pioneers & Ideas", "Niklaus Wirth"),
    ("wirths-law", "Wirth's law", "Pioneers & Ideas", "Wirth's law"),
    ("david-parnas", "David Parnas", "Pioneers & Ideas", "David Parnas"),
    ("oberon", "Oberon (programming language)", "The Wirth Family", "Oberon (language)"),
    ("oberon-os", "Oberon (operating system)", "The Wirth Family", "Oberon (OS)"),
    ("pascal", "Pascal (programming language)", "The Wirth Family", "Pascal"),
    ("modula-2", "Modula-2", "The Wirth Family", "Modula-2"),
    ("rust", "Rust (programming language)", "Systems Languages", "Rust"),
    ("c", "C (programming language)", "Systems Languages", "C"),
    ("go", "Go (programming language)", "Systems Languages", "Go"),
    ("plan-9", "Plan 9 from Bell Labs", "Systems & Web", "Plan 9"),
    ("sqlite", "SQLite", "Systems & Web", "SQLite"),
    ("webassembly", "WebAssembly", "Systems & Web", "WebAssembly"),
    ("http-3", "HTTP/3", "Systems & Web", "HTTP/3"),
]

SEED_BY_TITLE = {title.replace(" ", "_").lower(): slug for slug, title, _, _ in SEED_ARTICLES}

SKIP_NS_PREFIXES = (
    "file:", "image:", "special:", "help:", "wikipedia:", "category:",
    "portal:", "template:", "talk:", "user:", "module:", "book:", "draft:",
    "timedtext:", "mediawiki:", "wiktionary:", "wikibooks:", "wikisource:",
    "wikiquote:", "commons:", "meta:", "mw:", "d:", "q:", "s:", "w:",
    "template_talk:", "wikipedia_talk:", "category_talk:", "file_talk:",
)

DATE_MONTHS = (
    "january", "february", "march", "april", "may", "june",
    "july", "august", "september", "october", "november", "december",
)
DATE_RE = re.compile(
    rf"^(?:(?:\d{{1,2}}_)?(?:{'|'.join(DATE_MONTHS)})(?:_\d{{1,2}})?|\d{{3,4}}s?|\d{{4}}_in_\w+)$",
    re.I,
)


def slugify_title(title: str) -> str:
    key = title.replace(" ", "_").lower()
    if key in SEED_BY_TITLE:
        return SEED_BY_TITLE[key]
    norm = unicodedata.normalize("NFKD", title).encode("ascii", "ignore").decode("ascii")
    s = norm.lower().replace("+", "-plus").replace("#", "-sharp")
    s = re.sub(r"[^a-z0-9]+", "-", s).strip("-")
    if not s or s in ("portal", "index", "random", "search"):
        h = hashlib.sha1(title.encode("utf-8")).hexdigest()[:6]
        s = f"art-{s or 'page'}-{h}"
    if len(s) > 72:
        h = hashlib.sha1(title.encode("utf-8")).hexdigest()[:6]
        s = f"{s[:65].rstrip('-')}-{h}"
    return s


def is_valid_wiki_target(raw_target: str) -> bool:
    if not raw_target:
        return False
    low = raw_target.lower()
    if any(low.startswith(p) for p in SKIP_NS_PREFIXES):
        return False
    if ":" in raw_target and low.split(":", 1)[0] in (
        "doi", "isbn", "issn", "pmid", "pmc", "arxiv", "bibcode", "oclc", "s2cid", "hdl", "rfc"
    ):
        return False
    if DATE_RE.match(raw_target.replace(" ", "_")):
        return False
    if raw_target.startswith(("List_of_", "Category_", "Outline_of_")):
        return False
    return True


def fetch_url(url: str, retries: int = 4, timeout: int = 25) -> bytes:
    last_err: Exception | None = None
    for attempt in range(retries):
        req = urllib.request.Request(url, headers={"User-Agent": UA})
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                return resp.read()
        except urllib.error.HTTPError as e:
            last_err = e
            if e.code in (429, 500, 502, 503, 504):
                wait = float(e.headers.get("Retry-After") or (1.5 * (attempt + 1)))
                time.sleep(min(wait, 12.0))
                continue
            raise
        except Exception as e:
            last_err = e
            time.sleep(0.8 * (attempt + 1))
    assert last_err is not None
    raise last_err


def fetch_json(url: str) -> dict:
    return json.loads(fetch_url(url).decode("utf-8"))


def clean_text(s: str) -> str:
    s = html.unescape(s)
    s = s.replace("\xa0", " ").replace("\u200b", "").replace("\ufeff", "")
    s = re.sub(r"\[\s*(?:\d+|[a-z]|citation needed|clarification needed|dubious|note \d+|better source needed)\s*\](?!\()", "", s, flags=re.I)
    s = re.sub(r"[ \t\r\n]+", " ", s)
    s = re.sub(r"\s+([,.;:)\]])", r"\1", s)
    s = re.sub(r"([(\[])\s+", r"\1", s)
    return s.strip()


class WikiHtmlToLexDoc(HTMLParser):
    """Full-depth MediaWiki HTML -> LexDoc converter (prose, infobox, tables, code, links)."""

    SKIP_CLASSES = {
        "mw-editsection", "reference", "reflist", "navbox", "vertical-navbox",
        "metadata", "ambox", "mbox-small", "sistersitebox", "hatnote", "shortdescription",
        "toc", "catlinks", "noprint", "mw-empty-elt", "portal", "sidebar",
        "mw-references-wrap", "side-box", "box-More_citations_needed",
        "mw-authority-control", "navbox-styles", "sister-bar", "portal-bar",
        "mw-cite-backlink", "refbegin", "citation-needed-content",
    }
    STOP_HEADINGS = {
        "references", "external links", "further reading", "notes",
        "bibliography", "sources", "citations", "footnotes", "works cited",
    }

    def __init__(self, resolve_target_fn) -> None:
        super().__init__(convert_charrefs=True)
        self.resolve_target_fn = resolve_target_fn
        self.blocks: list[str] = []
        self.headings: list[str] = []
        self.infobox_rows: list[tuple[str, str]] = []
        self.outbound_wiki_targets: list[str] = []
        self.internal_links_count = 0

        self.skip_depth = 0
        self.stopped = False
        self.in_infobox = 0
        self.in_ib_tr = False
        self.in_ib_th = False
        self.in_ib_td = False
        self.ib_k: list[str] = []
        self.ib_v: list[str] = []

        # Simple wikitable -> GFM pipe table support
        self.in_wikitable = 0
        self.wt_rows: list[tuple[bool, list[str]]] = []
        self.wt_cur_row: list[str] = []
        self.wt_row_is_hdr = False
        self.wt_in_cell = False
        self.wt_cell_buf: list[str] = []
        self.other_table_depth = 0

        self.block_tag: str | None = None
        self.block_buf: list[str] = []
        self.in_pre = False
        self.pre_buf: list[str] = []
        self.list_stack: list[str] = []
        self.link_stack: list[tuple[str | None, list[str]]] = []
        self.bold_depth = 0
        self.italic_depth = 0
        self.code_depth = 0

    def _emit_inline(self, text: str) -> None:
        if self.link_stack:
            self.link_stack[-1][1].append(text)
        else:
            self.block_buf.append(text)

    def _flush_wikitable(self) -> None:
        rows = [r for r in self.wt_rows if r[1] and any(c for c in r[1])]
        self.wt_rows = []
        if len(rows) < 2 or len(rows) > 30:
            return
        ncols = max(len(r[1]) for r in rows)
        if ncols < 2 or ncols > 6:
            return
        # Ensure cells aren't giant prose walls
        max_cell = max(len(c) for _, cells in rows for c in cells)
        if max_cell > 140:
            return
        norm_rows = []
        for _, cells in rows:
            padded = [c.replace("|", "\\/") for c in cells[:ncols]]
            while len(padded) < ncols:
                padded.append("")
            norm_rows.append(padded)
        hdr = norm_rows[0]
        sep = ["---"] * ncols
        tbl = ["| " + " | ".join(hdr) + " |", "| " + " | ".join(sep) + " |"]
        for r in norm_rows[1:]:
            tbl.append("| " + " | ".join(r) + " |")
        self.blocks.append("\n".join(tbl))

    def _flush_block(self) -> None:
        if not self.block_tag:
            return
        raw = "".join(self.block_buf)
        raw = re.sub(r"\[\s*(?:\d+|[a-z]|citation needed|clarification needed|note \d+|better source needed)\s*\](?!\()", "", raw, flags=re.I)
        raw = re.sub(r"[ \t]+", " ", raw).strip()
        raw = re.sub(r"\(\s*[,;:]?\s*\)", "", raw)
        raw = re.sub(r"\s+([,.;:])", r"\1", raw)
        tag = self.block_tag
        self.block_tag = None
        self.block_buf = []
        self.link_stack.clear()
        self.bold_depth = 0
        self.italic_depth = 0
        self.code_depth = 0
        if not raw:
            return
        if tag in ("h2", "h3", "h4"):
            plain = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", raw)
            plain = re.sub(r"[`*_]", "", plain).strip()
            low = plain.lower()
            if tag == "h2" and low in self.STOP_HEADINGS:
                self.stopped = True
                return
            if not plain or low in ("contents",):
                return
            prefix = {"h2": "##", "h3": "###", "h4": "####"}[tag]
            self.headings.append(plain)
            self.blocks.append(f"{prefix} {plain}")
        elif tag == "blockquote":
            self.blocks.append(f"> {raw}")
        elif tag == "li":
            bullet = "1." if (self.list_stack and self.list_stack[-1] == "ol") else "-"
            self.blocks.append(f"{bullet} {raw}")
        else:
            if len(raw) >= 12:
                self.blocks.append(raw)

    def _resolve_href(self, href: str) -> str | None:
        if not href or href.startswith("#"):
            return None
        if href.startswith("/wiki/"):
            target = href[len("/wiki/"):].split("#", 1)[0]
            if not target:
                return None
            decoded = urllib.parse.unquote(target)
            if is_valid_wiki_target(decoded):
                self.outbound_wiki_targets.append(decoded.replace("_", " "))
            resolved = self.resolve_target_fn(decoded)
            if resolved:
                self.internal_links_count += 1
                return resolved
            low = decoded.lower()
            if any(low.startswith(p) for p in SKIP_NS_PREFIXES):
                return None
            safe = target.replace("(", "%28").replace(")", "%29")
            return f"https://en.wikipedia.org/wiki/{safe}"
        if href.startswith(("http://", "https://")):
            return href.replace("(", "%28").replace(")", "%29")
        return None

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if self.stopped:
            return
        amap = dict(attrs)
        cls = set((amap.get("class") or "").split())
        role = amap.get("role") or ""
        el_id = amap.get("id") or ""
        style = (amap.get("style") or "").replace(" ", "").lower()

        if self.skip_depth > 0:
            if tag not in ("br", "hr", "img", "input", "meta", "link", "col", "source", "wbr"):
                self.skip_depth += 1
            return

        if (
            tag in ("style", "script", "noscript", "sup", "figure", "math", "audio", "video", "svg")
            or (cls & self.SKIP_CLASSES)
            or role == "navigation"
            or el_id == "toc"
            or "display:none" in style
        ):
            if tag not in ("br", "hr", "img", "input", "meta", "link", "col", "source", "wbr"):
                self.skip_depth = 1
            return

        if self.in_infobox > 0:
            if tag == "table":
                self.in_infobox += 1
            elif self.in_infobox == 1:
                if tag == "tr":
                    self.in_ib_tr = True
                    self.ib_k = []
                    self.ib_v = []
                elif tag == "th":
                    self.in_ib_th = True
                elif tag == "td":
                    self.in_ib_td = True
                elif tag in ("br", "li") and self.in_ib_td:
                    self.ib_v.append(", ")
            return

        if self.in_wikitable > 0:
            if tag == "table":
                self.in_wikitable += 1
            elif self.in_wikitable == 1:
                if tag == "tr":
                    self.wt_cur_row = []
                    self.wt_row_is_hdr = False
                elif tag in ("th", "td"):
                    self.wt_in_cell = True
                    self.wt_cell_buf = []
                    if tag == "th":
                        self.wt_row_is_hdr = True
                elif tag in ("br", "li") and self.wt_in_cell:
                    self.wt_cell_buf.append(" ")
            return

        if self.other_table_depth > 0:
            if tag == "table":
                self.other_table_depth += 1
            return

        if tag == "table":
            self._flush_block()
            if "infobox" in cls and not self.infobox_rows:
                self.in_infobox = 1
            elif "wikitable" in cls:
                self.in_wikitable = 1
                self.wt_rows = []
            else:
                self.other_table_depth = 1
            return

        if tag == "pre":
            self._flush_block()
            self.in_pre = True
            self.pre_buf = []
            return

        if self.in_pre:
            return

        if tag in ("h2", "h3", "h4", "p", "blockquote"):
            self._flush_block()
            self.block_tag = tag
            self.block_buf = []
        elif tag in ("ul", "ol"):
            self._flush_block()
            self.list_stack.append(tag)
        elif tag == "li":
            self._flush_block()
            self.block_tag = "li"
            self.block_buf = []
        elif tag == "a" and self.block_tag is not None:
            href = self._resolve_href(amap.get("href") or "")
            self.link_stack.append((href, []))
        elif tag in ("b", "strong") and self.block_tag is not None:
            self.bold_depth += 1
            if self.bold_depth == 1:
                self._emit_inline("**")
        elif tag in ("i", "em") and self.block_tag is not None:
            self.italic_depth += 1
            if self.italic_depth == 1:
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
                    v = re.sub(r"\s*,\s*,+", ", ", v).strip(" ,;")
                    if k and v and len(k) <= 34 and len(v) <= 130 and len(self.infobox_rows) < 12:
                        self.infobox_rows.append((k, v))
            return

        if self.in_wikitable > 0:
            if tag == "table":
                self.in_wikitable -= 1
                if self.in_wikitable == 0:
                    self._flush_wikitable()
            elif self.in_wikitable == 1:
                if tag in ("th", "td") and self.wt_in_cell:
                    self.wt_in_cell = False
                    self.wt_cur_row.append(clean_text("".join(self.wt_cell_buf)))
                    self.wt_cell_buf = []
                elif tag == "tr" and self.wt_cur_row:
                    self.wt_rows.append((self.wt_row_is_hdr, self.wt_cur_row))
                    self.wt_cur_row = []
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
                if code and len(code.splitlines()) <= 64:
                    self.blocks.append(f"```\n{code}\n```")
            return

        if tag == "a" and self.link_stack:
            href, buf = self.link_stack.pop()
            lbl = "".join(buf).strip()
            if lbl:
                if href and self.block_tag not in ("h2", "h3", "h4"):
                    safe_lbl = lbl.replace("[", "(").replace("]", ")")
                    self._emit_inline(f"[{safe_lbl}]({href})")
                else:
                    self._emit_inline(lbl)
        elif tag in ("b", "strong") and self.block_tag is not None and self.bold_depth > 0:
            self.bold_depth -= 1
            if self.bold_depth == 0:
                self._emit_inline("**")
        elif tag in ("i", "em") and self.block_tag is not None and self.italic_depth > 0:
            self.italic_depth -= 1
            if self.italic_depth == 0:
                self._emit_inline("*")
        elif tag == "code" and self.block_tag is not None and self.code_depth > 0:
            self.code_depth -= 1
            if self.code_depth == 0:
                self._emit_inline("`")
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
        if self.in_wikitable > 0:
            if self.in_wikitable == 1 and self.wt_in_cell:
                self.wt_cell_buf.append(data)
            return
        if self.in_pre:
            self.pre_buf.append(data)
            return
        if self.block_tag is not None:
            self._emit_inline(data)


def cache_key(title: str) -> str:
    return hashlib.sha1(title.replace(" ", "_").lower().encode("utf-8")).hexdigest()[:16]


def fetch_parse_cached(title: str, cache_dir: Path) -> dict | None:
    pdir = cache_dir / "parse"
    pdir.mkdir(parents=True, exist_ok=True)
    fp = pdir / f"{cache_key(title)}.json"
    if fp.exists():
        try:
            return json.loads(fp.read_text(encoding="utf-8"))
        except Exception:
            pass
    q = urllib.parse.quote(title)
    url = (
        f"https://en.wikipedia.org/w/api.php?action=parse&page={q}"
        f"&prop=text|displaytitle|revid&redirects=1&format=json&formatversion=2"
    )
    try:
        data = fetch_json(url)
    except Exception:
        return None
    if "error" in data or "parse" not in data:
        return None
    p = data["parse"]
    out = {
        "title": p.get("title") or title,
        "displaytitle": p.get("displaytitle") or p.get("title") or title,
        "revid": int(p.get("revid") or 0),
        "text": p.get("text") or "",
    }
    fp.write_text(json.dumps(out), encoding="utf-8")
    return out


def batch_query_metadata(titles: list[str], cache_dir: Path) -> tuple[dict[str, str], dict[str, dict]]:
    """Resolve redirects + URLs + lead thumbnail metadata in 50-title batches."""
    mdir = cache_dir / "meta"
    mdir.mkdir(parents=True, exist_ok=True)
    alias_to_canon: dict[str, str] = {}
    meta_by_canon: dict[str, dict] = {}

    # Check cached batch map first if we want per-title cache
    missing: list[str] = []
    for t in titles:
        fp = mdir / f"{cache_key(t)}.json"
        if fp.exists():
            try:
                rec = json.loads(fp.read_text(encoding="utf-8"))
                canon = rec.get("canon")
                if canon:
                    alias_to_canon[t.replace(" ", "_").lower()] = canon
                    alias_to_canon[canon.replace(" ", "_").lower()] = canon
                    if rec.get("meta"):
                        meta_by_canon[canon] = rec["meta"]
                continue
            except Exception:
                pass
        missing.append(t)

    BATCH = 45
    for i in range(0, len(missing), BATCH):
        chunk = missing[i : i + BATCH]
        joined = "|".join(chunk)
        url = (
            f"https://en.wikipedia.org/w/api.php?action=query"
            f"&titles={urllib.parse.quote(joined, safe='|')}"
            f"&prop=pageimages|info&inprop=url&piprop=thumbnail|name&pithumbsize=520"
            f"&redirects=1&format=json&formatversion=2"
        )
        try:
            data = fetch_json(url).get("query", {})
        except Exception:
            time.sleep(1.0)
            continue

        norm_map = {n["from"]: n["to"] for n in data.get("normalized", [])}
        redir_map = {r["from"]: r["to"] for r in data.get("redirects", [])}
        pages = {}
        for pg in data.get("pages", []):
            if pg.get("missing") or pg.get("invalid") or int(pg.get("ns", 0)) != 0:
                continue
            ct = pg["title"]
            pages[ct] = {
                "title": ct,
                "fullurl": pg.get("fullurl") or f"https://en.wikipedia.org/wiki/{urllib.parse.quote(ct.replace(' ', '_'))}",
                "thumbnail": pg.get("thumbnail"),
                "pageimage": pg.get("pageimage") or "",
            }

        for orig in chunk:
            cur = norm_map.get(orig, orig)
            seen = set()
            while cur in redir_map and cur not in seen:
                seen.add(cur)
                cur = redir_map[cur]
            fp = mdir / f"{cache_key(orig)}.json"
            if cur in pages:
                meta = pages[cur]
                alias_to_canon[orig.replace(" ", "_").lower()] = cur
                alias_to_canon[cur.replace(" ", "_").lower()] = cur
                meta_by_canon[cur] = meta
                fp.write_text(json.dumps({"canon": cur, "meta": meta}), encoding="utf-8")
            else:
                fp.write_text(json.dumps({"canon": None}), encoding="utf-8")
        time.sleep(0.1)

    return alias_to_canon, meta_by_canon


def download_thumbnail(slug: str, thumb: dict, media_dir: Path, cache_dir: Path) -> tuple[str, int, int] | None:
    if not thumb or not thumb.get("source"):
        return None
    src_u = thumb["source"]
    ext = Path(urllib.parse.urlparse(src_u).path).suffix.lower()
    if ext not in (".png", ".jpg", ".jpeg", ".webp"):
        ext = ".png"
    if ".svg." in src_u.lower():
        ext = ".png"
    w = int(thumb.get("width") or 480)
    h = int(thumb.get("height") or 360)
    out_name = f"{slug}{ext}"
    out_path = media_dir / out_name
    cdir = cache_dir / "media"
    cdir.mkdir(parents=True, exist_ok=True)
    cpath = cdir / f"{cache_key(src_u)}{ext}"
    if cpath.exists() and cpath.stat().st_size > 200:
        shutil.copy2(cpath, out_path)
        return (f"./media/{out_name}", w, h)
    if out_path.exists() and out_path.stat().st_size > 200:
        shutil.copy2(out_path, cpath)
        return (f"./media/{out_name}", w, h)
    try:
        raw = fetch_url(src_u, retries=2, timeout=15)
        if len(raw) < 200:
            return None
        cpath.write_bytes(raw)
        out_path.write_bytes(raw)
        return (f"./media/{out_name}", w, h)
    except Exception:
        return None


def convert_article_to_lexd(
    slug: str,
    pdata: dict,
    meta: dict,
    cat_badge: str,
    resolve_target_fn,
    img_info: tuple[str, int, int] | None,
) -> dict:
    real_title = re.sub(r"<[^>]+>", "", pdata.get("displaytitle") or pdata.get("title") or slug)
    real_title = html.unescape(real_title).strip()
    revid = int(pdata.get("revid") or 0)
    fullurl = (meta or {}).get("fullurl") or f"https://en.wikipedia.org/wiki/{urllib.parse.quote(real_title.replace(' ', '_'))}"
    pageimage = (meta or {}).get("pageimage") or ""

    parser = WikiHtmlToLexDoc(resolve_target_fn)
    parser.feed(pdata.get("text") or "")
    parser._flush_block()

    blocks = parser.blocks

    lines: list[str] = [
        "---",
        f"title: {real_title}",
        f"published: Wikipedia · rev {revid}",
        f"tags: [{cat_badge}, CC BY-SA 4.0]",
        "---",
        "",
        f"# {real_title}",
        "",
    ]

    if parser.infobox_rows:
        safe_title = real_title.replace('"', "'")
        lines.append(f'::: aside "{safe_title}"')
        for k, v in parser.infobox_rows:
            lines.append(f"- **{k}:** {v}")
        lines.append(":::")
        lines.append("")

    lead_emitted = False
    for b in blocks:
        lines.append(b)
        lines.append("")
        if not lead_emitted and not b.startswith(("#", "-", ">", "`", "|")):
            lead_emitted = True
            if img_info:
                img_url, img_w, img_h = img_info
                is_logo = img_url.endswith(".png") and abs(img_w - img_h) <= int(max(img_w, img_h) * 0.35)
                maxw = min(img_w, 210 if is_logo else (320 if img_h > img_w else 380))
                safe_alt = real_title.replace('"', "'")
                lines.append(f'![image aspect={img_w}:{img_h} maxw={maxw} alt="{safe_alt}"]({img_url})')
                lines.append("")

    lines.append("---")
    lines.append("")
    lines.append("## Source & License")
    lines.append("")
    credit = f" Lead illustration via Wikimedia Commons (`File:{pageimage}`)." if (img_info and pageimage) else ""
    safe_src_url = fullurl.replace("(", "%28").replace(")", "%29")
    lines.append(
        f"Adapted from the Wikipedia article [{real_title}]({safe_src_url}) (revision `{revid}`), "
        f"available under the [Creative Commons Attribution-ShareAlike 4.0 License](https://creativecommons.org/licenses/by-sa/4.0/).{credit} "
        f"Rendered directly from script-free `text/lex-doc` inside WebGL2 by `lexview.wasm`."
    )
    lines.append("")

    summary = ""
    for b in blocks:
        if not b.startswith(("#", "-", ">", "`", "|")) and len(b) > 30:
            plain = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", b)
            plain = re.sub(r"[`*_]", "", plain).strip()
            summary = plain[:150]
            break

    return {
        "slug": slug,
        "title": real_title,
        "category": cat_badge,
        "summary": summary,
        "headings": parser.headings[:16],
        "internal_links": parser.internal_links_count,
        "blocks": len(blocks),
        "lexd": "\n".join(lines),
    }


def build_portal_lexd(
    total_articles: int,
    total_links: int,
    seed_infos: list[tuple[str, str, str, int]],
    top_connected: list[tuple[str, str, int]],
    all_entries: list[dict],
) -> str:
    lines: list[str] = [
        "---",
        "title: LexWiki — Encyclopedia Explorer",
        f"published: {total_articles} interconnected Wikipedia articles",
        "tags: [LexView, Wikipedia, CC BY-SA 4.0]",
        "---",
        "",
        "# LexWiki",
        "",
        '::: aside "About This Graph"',
        f"- **Articles:** {total_articles} full Wikipedia pages",
        f"- **Internal links:** {total_links:,} instant `/wiki/` jumps",
        "- **Seed topics:** 14 inspirations + depth-1 link graph",
        "- **Format:** Pure script-free `text/lex-doc` + WebGL2",
        "- **License:** Wikipedia CC BY-SA 4.0",
        ":::",
        "",
        f"Welcome to **LexWiki**, a fast, script-free encyclopedia rendered directly in WebGL2 by `lexview.wasm`. "
        f"Starting from 14 foundational computing articles and following every linked Wikipedia page across them, "
        f"this local graph holds **{total_articles} full-depth articles** connected by **{total_links:,} instant internal links**. "
        f"Use the **Search** bar above (`/`), hit **Random**, or start exploring below.",
        "",
        "## Starting Points (14 Seed Articles)",
        "",
    ]
    by_cat: dict[str, list[tuple[str, str, int]]] = {}
    for slug, title, cat, nblk in seed_infos:
        by_cat.setdefault(cat, []).append((slug, title, nblk))
    for cat, items in by_cat.items():
        lines.append(f"### {cat}")
        lines.append("")
        for slug, title, nblk in items:
            lines.append(f"- [{title}](/wiki/{slug}) — {nblk} sections & blocks")
        lines.append("")

    lines.append("## Most-Connected Articles Across the Graph")
    lines.append("")
    lines.append("| Article | Seed Citations | Article | Seed Citations |")
    lines.append("| --- | --- | --- | --- |")
    half = (len(top_connected) + 1) // 2
    for i in range(half):
        l_slug, l_t, l_c = top_connected[i]
        left = f"[{l_t}](/wiki/{l_slug}) | {l_c}"
        if i + half < len(top_connected):
            r_slug, r_t, r_c = top_connected[i + half]
            right = f"[{r_t}](/wiki/{r_slug}) | {r_c}"
        else:
            right = " | "
        lines.append(f"| {left} | {right} |")
    lines.append("")

    lines.append("## Browse A–Z (Sample)")
    lines.append("")
    # Group links compactly by first letter (inline links per letter!)
    by_letter: dict[str, list[tuple[str, str]]] = {}
    for e in sorted(all_entries, key=lambda x: x["title"].lower()):
        ch = e["title"][0].upper() if e["title"] else "#"
        if not ("A" <= ch <= "Z"):
            ch = "#"
        by_letter.setdefault(ch, []).append((e["slug"], e["title"]))
    for ch in sorted(by_letter.keys()):
        items = by_letter[ch]
        shown = items[:28]
        links_str = " · ".join(f"[{t}](/wiki/{s})" for s, t in shown)
        more = f" *… (+{len(items) - len(shown)} more via Search)*" if len(items) > len(shown) else ""
        lines.append(f"**{ch}** ({len(items)}): {links_str}{more}")
        lines.append("")

    lines.append("---")
    lines.append("")
    lines.append(
        "All encyclopedia text is adapted from [Wikipedia](https://en.wikipedia.org/wiki/Main_Page) under "
        "[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Every article page links directly to its exact Wikipedia revision."
    )
    lines.append("")
    return "\n".join(lines)


def build_site_lexsh(font_sha256: str, total_articles: int) -> str:
    quick = [
        ("portal", "LexWiki Start Portal", f"Browse all {total_articles} articles"),
        ("niklaus-wirth", "Niklaus Wirth", "Pioneers & Ideas"),
        ("oberon", "Oberon (programming language)", "The Wirth Family"),
        ("rust", "Rust (programming language)", "Systems Languages"),
        ("plan-9", "Plan 9 from Bell Labs", "Systems & Web"),
        ("sqlite", "SQLite", "Systems & Web"),
        ("webassembly", "WebAssembly", "Systems & Web"),
        ("david-parnas", "David Parnas", "Pioneers & Ideas"),
    ]
    quick_xml = "\n".join(
        f'      <Item id="{s}" pad="2 3"><Col gap="1"><Text weight="semibold" size="sm">{html.escape(t)}</Text>'
        f'<Text size="xs" color="text-muted">{html.escape(sub)}</Text></Col></Item>'
        for s, t, sub in quick
    )
    return f"""<Shell dir="col" w="grow" h="grow" theme="auto">
  <Theme name="wiki-light" label="Light" scheme="light"
         bg="#ffffff" surface="#f8f9fa" surface_raised="#ffffff"
         text="#202122" text_muted="#54595d" accent="#3366cc"
         border_subtle="#eaecf0" border_strong="#a2a9b1" />
  <Theme name="wiki-dark" label="Dark" scheme="dark"
         bg="#101418" surface="#1a1f24" surface_raised="#20262d"
         text="#eaecf0" text_muted="#a2a9b1" accent="#6b9eff"
         border_subtle="#2b323a" border_strong="#54595d" />
  <Font role="display" name="Wiki Serif" src="./fonts/wiki-serif-bold.woff2"
        weight="700" integrity="sha256-{font_sha256}" />

  <Param name="page" value="niklaus-wirth" url="query" history="push" />
  <Param name="search_open" value="false" />

  <Row h="fixed(52)" pad="0 4" gap="3" align="center" bg="surface-raised" border_b="subtle">
    <Text font="display" weight="bold" size="lg">LexWiki</Text>
    <Badge label="{total_articles} articles · CC BY-SA 4.0" />
    <Input id="q" w="grow(1)" placeholder="Search {total_articles} encyclopedia articles... ( / )"
           on:focus="set(search_open = true)"
           trigger="input delay:90ms" concurrency="latest"
           get="/wiki/search?q={{q}}" target="#results" swap="replace" />
    <Button id="btn-portal" variant="ghost" label="Browse" navigate="/wiki/portal" />
    <Button id="btn-random" variant="ghost" label="Random" navigate="/wiki/__random__" />
    <Button id="btn-wp" variant="ghost" label="Wikipedia.org" navigate="https://en.wikipedia.org/wiki/Main_Page" />
  </Row>

  <Popover id="search_popover" open="{{search_open}}" anchor="q" align="bottom-start" w="fixed(460)" dismiss="light">
    <Scroll id="results" h="fit(0..360)" arrow_nav="vertical"
            on:pick="set(page = event.id); set(search_open = false)">
      <Col gap="1">
{quick_xml}
      </Col>
    </Scroll>
  </Popover>

  <Row w="grow" h="grow(1)">
    <Viewport w="grow(1)" h="grow" bg="bg">
      <Mount slot="reader" src="/wiki/docs/{{page}}.lexd" defer="eager" expect="doc" />
    </Viewport>
  </Row>
</Shell>
"""


def build_index_html(font_sha256: str, total_articles: int) -> str:
    return rf"""<!doctype html>
<html lang="en" data-theme="wiki-light">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<meta name="robots" content="noindex, nofollow, noarchive" />
<title>LexWiki — {total_articles} Wikipedia Articles in LexView</title>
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
  .brand {{ font-weight: 700; display: flex; align-items: center; gap: 6px; margin-right: 4px; flex-shrink: 0; cursor: pointer; }}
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
    <div class="brand" id="brand-home" title="Go to LexWiki Start Portal"><span class="brand-dot"></span>LexWiki</div>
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
    const TOTAL_ARTICLES = {total_articles};
    const qp = new URLSearchParams(location.search);
    let currentPage = qp.get('page') || 'niklaus-wirth';
    let currentTheme = qp.get('theme') || 'auto';
    let currentScale = Math.max(85, Math.min(140, Number(qp.get('scale')) || 100));
    let currentRtl = qp.get('rtl') === '1';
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
    let siteShellSrc = '', searchIndex = [], slugMap = new Map(), activeDocSrc = '', activeShellSrc = '';

    function isMobile() {{ return window.innerWidth <= 768; }}
    function xmlEsc(s) {{ return String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;'); }}
    async function fetchText(u) {{ const r = await fetch(u); if (!r.ok) throw new Error(r.status); return r.text(); }}
    async function loadDocText(slug) {{
      if (docCache.has(slug)) return docCache.get(slug);
      try {{
        const t = await fetchText(`./docs/${{slug}}.lexd`);
        if (docCache.size >= 4) docCache.delete(docCache.keys().next().value);
        docCache.set(slug, t);
        return t;
      }} catch {{
        return fetchText('./docs/portal.lexd');
      }}
    }}

    function buildSearchFragment(query) {{
      const q = (query || '').trim().toLowerCase();
      const hits = [];
      if (!q) {{
        const seeds = searchIndex.slice(0, 10);
        for (const [slug, title, cat] of seeds) hits.push({{ slug, title, sub: cat, score: 0 }});
      }} else {{
        for (let i = 0; i < searchIndex.length; i++) {{
          const [slug, title, cat, sum] = searchIndex[i];
          const lt = title.toLowerCase();
          if (lt === q) hits.push({{ slug, title, sub: cat, score: 0 }});
          else if (lt.startsWith(q)) hits.push({{ slug, title, sub: cat, score: 1 }});
          else if (lt.includes(q) || slug.includes(q)) hits.push({{ slug, title, sub: cat, score: 2 }});
          else if (sum && sum.toLowerCase().includes(q)) hits.push({{ slug, title, sub: `${{cat}} · ${{sum.slice(0, 48)}}…`, score: 3 }});
          if (hits.length >= 60) break;
        }}
        hits.sort((a, b) => a.score - b.score || a.title.length - b.title.length);
      }}
      const top = hits.slice(0, 10);
      if (!top.length) return `<Col gap="1" pad="2"><Text size="sm" color="text-muted">No matching articles in ${{TOTAL_ARTICLES}}-page graph</Text></Col>`;
      return `<Col gap="1">\n${{top.map((h) => `<Item id="${{xmlEsc(h.slug)}}" pad="2 3"><Col gap="1"><Text weight="semibold" size="sm">${{xmlEsc(h.title)}}</Text><Text size="xs" color="text-muted">${{xmlEsc(h.sub)}}</Text></Col></Item>`).join('\n')}}\n</Col>`;
    }}

    function buildMobileShell(page) {{
      return `<Shell dir="col" w="grow" h="grow" theme="${{xmlEsc(currentTheme)}}">
  <Theme name="wiki-light" label="Light" scheme="light" bg="#ffffff" surface="#f8f9fa" surface_raised="#ffffff" text="#202122" text_muted="#54595d" accent="#3366cc" border_subtle="#eaecf0" border_strong="#a2a9b1" />
  <Theme name="wiki-dark" label="Dark" scheme="dark" bg="#101418" surface="#1a1f24" surface_raised="#20262d" text="#eaecf0" text_muted="#a2a9b1" accent="#6b9eff" border_subtle="#2b323a" border_strong="#54595d" />
  <Font role="display" name="Wiki Serif" src="./fonts/wiki-serif-bold.woff2" weight="700" integrity="sha256-${{FONT_SHA}}" />
  <Param name="page" value="${{xmlEsc(page)}}" url="query" history="push" />
  <Param name="search_open" value="false" />
  <Row h="fixed(46)" pad="0 2" gap="2" align="center" bg="surface-raised" border_b="subtle">
    <Text font="display" weight="bold" size="md">LexWiki</Text>
    <Input id="q" w="grow(1)" placeholder="Search ${{TOTAL_ARTICLES}} articles..."
           on:focus="set(search_open = true)" trigger="input delay:90ms" concurrency="latest"
           get="/wiki/search?q={{q}}" target="#results" swap="replace" />
    <Button id="btn-portal" variant="ghost" label="Browse" navigate="/wiki/portal" />
    <Button id="btn-random" variant="ghost" label="Rnd" navigate="/wiki/__random__" />
  </Row>
  <Popover id="search_popover" open="{{search_open}}" anchor="q" align="bottom-start" w="match-anchor" dismiss="light">
    <Scroll id="results" h="fit(0..280)" arrow_nav="vertical" on:pick="set(page = event.id); set(search_open = false)">
      ${{buildSearchFragment('')}}
    </Scroll>
  </Popover>
  <Row w="grow" h="grow(1)">
    <Viewport w="grow(1)" h="grow" bg="bg">
      <Mount slot="reader" src="/wiki/docs/{{page}}.lexd" defer="eager" expect="doc" />
    </Viewport>
  </Row>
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
      if (slug === '__random__' && searchIndex.length > 1) {{
        const pick = searchIndex[Math.floor(Math.random() * searchIndex.length)];
        slug = pick[0];
      }}
      currentPage = (slug === 'portal' || slugMap.has(slug)) ? slug : 'portal';
      const entry = slugMap.get(currentPage);
      document.title = entry ? `${{entry[1]}} — LexWiki (LexView)` : `LexWiki — ${{TOTAL_ARTICLES}} Wikipedia Articles`;
      activeDocSrc = await loadDocText(currentPage);
      host.mountStream(`/wiki/docs/${{currentPage}}.lexd`, 2, activeDocSrc);
      host.setParam('page', currentPage);
      host.ex.lv_set_doc_scroll(0);
      if (push) pushUrl(false);
      host.render();
      refreshInspector();
    }}

    async function loadWorkspace(push = false) {{
      activeShellSrc = isMobile() ? buildMobileShell(currentPage) : siteShellSrc;
      host.loadShell(activeShellSrc);
      host.setParam('page', currentPage);
      activeDocSrc = await loadDocText(currentPage);
      host.mountStream(`/wiki/docs/${{currentPage}}.lexd`, 2, activeDocSrc);
      const entry = slugMap.get(currentPage);
      document.title = entry ? `${{entry[1]}} — LexWiki (LexView)` : `LexWiki — ${{TOTAL_ARTICLES}} Wikipedia Articles`;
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
          if (slug === '__random__') return location.pathname;
          const u = new URL(location.href);
          u.searchParams.set('page', slug);
          return u.pathname + u.search;
        }}
        return href;
      }},
      onToggleSource() {{ sourceOpen = !sourceOpen; syncControls(); refreshInspector(); }},
      onTelemetry(t) {{
        const wasmKB = (host.wasmBytesLen / 1024).toFixed(1);
        telemetryEl.textContent = `${{wasmKB}} KB wasm · ${{TOTAL_ARTICLES}} pages · ${{t.quadCount}}q · ${{(t.layoutMs + t.renderMs).toFixed(1)}} ms`;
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

    document.getElementById('brand-home').addEventListener('click', () => navigateToPage('portal', true));
    document.getElementById('theme-seg').addEventListener('click', (e) => {{
      const btn = e.target.closest('button[data-theme]');
      if (!btn) return;
      currentTheme = btn.dataset.theme;
      host.setTheme(currentTheme);
      syncControls();
      pushUrl(true);
      host.render();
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
    [siteShellSrc, searchIndex] = await Promise.all([
      fetchText('./site.lexsh'),
      fetch('./search-index.json').then((r) => r.json()),
    ]);
    for (const row of searchIndex) slugMap.set(row[0], row);
    await loadWorkspace(true);
  </script>
</body>
</html>
"""


def main() -> None:
    ap = argparse.ArgumentParser(description="Build deep depth-1 Wikipedia LexWiki site")
    ap.add_argument("--out", required=True, help="Output directory for LexWiki preview")
    ap.add_argument("--web", default="", help="Path to lexview/web runtime directory")
    ap.add_argument("--font", default="/home/chris/Work/postmark/web/fonts/postmark-serif-bold.woff2")
    ap.add_argument("--cache", default="/tmp/lexwiki-wiki-cache", help="Local disk cache for Wikipedia API responses")
    ap.add_argument("--workers", type=int, default=5, help="Polite concurrent workers for Wikipedia API")
    ap.add_argument("--max-linked", type=int, default=0, help="Max linked depth-1 articles (0 = all linked from seeds)")
    ap.add_argument("--max-images", type=int, default=160, help="Max lead Commons thumbnails to download locally")
    ap.add_argument("--html-only", action="store_true", help="Only regenerate site.lexsh/index.html")
    args = ap.parse_args()

    repo_root = Path(__file__).resolve().parents[2]
    web_dir = Path(args.web) if args.web else (repo_root / "lexview" / "web")
    out_dir = Path(args.out)
    docs_dir = out_dir / "docs"
    media_dir = out_dir / "media"
    fonts_dir = out_dir / "fonts"
    cache_dir = Path(args.cache)
    for d in (out_dir, docs_dir, media_dir, fonts_dir, cache_dir):
        d.mkdir(parents=True, exist_ok=True)

    # Copy LexView runtime
    for f in ("lexview.wasm", "lexview-host.js", "lexw-runner.js"):
        shutil.copy2(web_dir / f, out_dir / f)

    # Copy self-hosted Serif display font + SHA-256
    font_dst = fonts_dir / "wiki-serif-bold.woff2"
    font_src = Path(args.font)
    if font_src.exists():
        shutil.copy2(font_src, font_dst)
    font_sha256 = hashlib.sha256(font_dst.read_bytes()).hexdigest()

    # Clean obsolete nav.lexsh if present
    nav_old = out_dir / "nav.lexsh"
    if nav_old.exists():
        nav_old.unlink()

    if args.html_only:
        idx = json.loads((out_dir / "search-index.json").read_text(encoding="utf-8"))
        total_articles = len(idx)
        (out_dir / "site.lexsh").write_text(build_site_lexsh(font_sha256, total_articles), encoding="utf-8")
        (out_dir / "index.html").write_text(build_index_html(font_sha256, total_articles), encoding="utf-8")
        print(f"==> Rebuilt HTML/Shell for {total_articles} articles in {out_dir}")
        return

    t0 = time.time()
    print(f"==> Phase 1: Fetching {len(SEED_ARTICLES)} seed articles at full depth...")
    seed_parsed: dict[str, dict] = {}
    seed_targets = Counter()
    for slug, title, _cat, _lbl in SEED_ARTICLES:
        p = fetch_parse_cached(title, cache_dir)
        if not p:
            print(f"  WARN: failed seed {title}")
            continue
        seed_parsed[title] = p
        # Dry-parse to collect every outbound Wikipedia link in full seed body
        dry = WikiHtmlToLexDoc(lambda _t: None)
        dry.feed(p["text"])
        dry._flush_block()
        for tgt in set(dry.outbound_wiki_targets):
            seed_targets[tgt] += 1

    seed_titles_set = {t for _, t, _, _ in SEED_ARTICLES}
    print(f"    Collected {len(seed_targets)} unique outbound targets across {len(seed_parsed)} full seed pages ({time.time()-t0:.1f}s)")

    print("==> Phase 2: Resolving redirects & metadata in 45-title batches...")
    all_query_titles = list(seed_titles_set | set(seed_targets.keys()))
    alias_to_canon, meta_by_canon = batch_query_metadata(all_query_titles, cache_dir)

    # Deduplicate canonical titles and count seed in-degree
    canon_indegree = Counter()
    for raw_t, cnt in seed_targets.items():
        canon = alias_to_canon.get(raw_t.replace(" ", "_").lower())
        if canon and is_valid_wiki_target(canon):
            canon_indegree[canon] += cnt

    seed_canons: dict[str, tuple[str, str]] = {}  # canon_title -> (slug, category)
    for slug, title, cat, _lbl in SEED_ARTICLES:
        canon = alias_to_canon.get(title.replace(" ", "_").lower(), title)
        seed_canons[canon] = (slug, cat)

    # Order depth-1 linked articles by seed in-degree descending
    linked_canons = [c for c, _ in canon_indegree.most_common() if c not in seed_canons]
    if args.max_linked > 0:
        linked_canons = linked_canons[: args.max_linked]

    print(f"    Resolved {len(seed_canons)} seeds + {len(linked_canons)} unique linked articles ({time.time()-t0:.1f}s)")

    print(f"==> Phase 3: Fetching {len(linked_canons)} depth-1 articles ({args.workers} polite workers, cached)...")
    parsed_by_canon: dict[str, dict] = {}
    for slug, title, _cat, _lbl in SEED_ARTICLES:
        canon = alias_to_canon.get(title.replace(" ", "_").lower(), title)
        if title in seed_parsed:
            parsed_by_canon[canon] = seed_parsed[title]

    done_cnt = 0
    lock = threading.Lock()

    def worker(canon_title: str) -> tuple[str, dict | None]:
        p = fetch_parse_cached(canon_title, cache_dir)
        return canon_title, p

    with ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        futs = [pool.submit(worker, c) for c in linked_canons]
        for fut in as_completed(futs):
            ct, pdata = fut.result()
            with lock:
                done_cnt += 1
                if pdata:
                    parsed_by_canon[ct] = pdata
                if done_cnt % 100 == 0 or done_cnt == len(linked_canons):
                    print(f"    [{done_cnt}/{len(linked_canons)}] fetched ({len(parsed_by_canon)} total parsed, {time.time()-t0:.1f}s)")

    # Assign unique slugs to every fetched canonical article
    canon_to_slug: dict[str, str] = {}
    used_slugs: set[str] = {"portal"}
    for canon, (sslug, _cat) in seed_canons.items():
        if canon in parsed_by_canon:
            canon_to_slug[canon] = sslug
            used_slugs.add(sslug)

    for canon in linked_canons:
        if canon not in parsed_by_canon:
            continue
        base = slugify_title(canon)
        slug = base
        if slug in used_slugs:
            slug = f"{base}-{hashlib.sha1(canon.encode('utf-8')).hexdigest()[:5]}"
        used_slugs.add(slug)
        canon_to_slug[canon] = slug

    # Complete lookup map (canonical titles + all redirect aliases -> /wiki/<slug>)
    lower_to_slug: dict[str, str] = {}
    for canon, slug in canon_to_slug.items():
        lower_to_slug[canon.replace(" ", "_").lower()] = slug
    for alias_low, canon in alias_to_canon.items():
        if canon in canon_to_slug:
            lower_to_slug[alias_low] = canon_to_slug[canon]

    def resolve_target(decoded_target: str) -> str | None:
        key = decoded_target.replace(" ", "_").lower()
        s = lower_to_slug.get(key)
        return f"/wiki/{s}" if s else None

    # Download lead thumbnails for seeds + highest-connected articles
    print(f"==> Phase 4: Downloading up to {args.max_images} lead Commons thumbnails...")
    img_priority = list(seed_canons.keys()) + [c for c in linked_canons if c in canon_to_slug]
    img_map: dict[str, tuple[str, int, int]] = {}
    img_candidates = [
        c for c in img_priority
        if c in canon_to_slug and (meta_by_canon.get(c) or {}).get("thumbnail")
    ][: args.max_images]

    with ThreadPoolExecutor(max_workers=4) as pool:
        futs = {
            pool.submit(download_thumbnail, canon_to_slug[c], meta_by_canon[c]["thumbnail"], media_dir, cache_dir): c
            for c in img_candidates
        }
        for fut in as_completed(futs):
            c = futs[fut]
            res = fut.result()
            if res:
                img_map[c] = res
    print(f"    Ready with {len(img_map)} local lead images ({time.time()-t0:.1f}s)")

    # Phase 5: Convert every article to full-depth .lexd with full-corpus cross-links
    print(f"==> Phase 5: Writing {len(canon_to_slug)} cross-linked .lexd articles...")
    # Clear old .lexd files first so no stale slugs remain
    for old in docs_dir.glob("*.lexd"):
        old.unlink()

    all_entries: list[dict] = []
    seed_infos: list[tuple[str, str, str, int]] = []
    total_internal_links = 0

    ordered_canons = [c for _, t, _, _ in SEED_ARTICLES for c in [alias_to_canon.get(t.replace(" ", "_").lower(), t)] if c in canon_to_slug]
    seen_ord = set(ordered_canons)
    for c in linked_canons:
        if c in canon_to_slug and c not in seen_ord:
            ordered_canons.append(c)
            seen_ord.add(c)

    for canon in ordered_canons:
        slug = canon_to_slug[canon]
        is_seed = canon in seed_canons
        cat_badge = seed_canons[canon][1] if is_seed else (f"Linked · {canon_indegree[canon]} seeds" if canon_indegree[canon] >= 2 else "Wikipedia")
        art = convert_article_to_lexd(
            slug=slug,
            pdata=parsed_by_canon[canon],
            meta=meta_by_canon.get(canon) or {},
            cat_badge=cat_badge,
            resolve_target_fn=resolve_target,
            img_info=img_map.get(canon),
        )
        (docs_dir / f"{slug}.lexd").write_text(art["lexd"], encoding="utf-8")
        total_internal_links += art["internal_links"]
        all_entries.append(art)
        if is_seed:
            seed_infos.append((slug, art["title"], seed_canons[canon][1], art["blocks"]))

    top_connected = [
        (canon_to_slug[c], parsed_by_canon[c].get("title") or c, canon_indegree[c])
        for c, _ in canon_indegree.most_common(60)
        if c in canon_to_slug and c not in seed_canons
    ][:36]

    portal_lexd = build_portal_lexd(
        total_articles=len(all_entries),
        total_links=total_internal_links,
        seed_infos=seed_infos,
        top_connected=top_connected,
        all_entries=all_entries,
    )
    (docs_dir / "portal.lexd").write_text(portal_lexd, encoding="utf-8")

    # Compact search index: [slug, title, badge, summary]
    search_rows = [
        ["portal", "LexWiki Start Portal", f"{len(all_entries)} articles", "Browse all 14 seed inspirations and most-connected topics"],
    ]
    for e in all_entries:
        search_rows.append([e["slug"], e["title"], e["category"], e["summary"]])
    (out_dir / "search-index.json").write_text(json.dumps(search_rows, separators=(",", ":")), encoding="utf-8")

    total_articles = len(all_entries)
    (out_dir / "site.lexsh").write_text(build_site_lexsh(font_sha256, total_articles), encoding="utf-8")
    (out_dir / "index.html").write_text(build_index_html(font_sha256, total_articles), encoding="utf-8")

    print(
        f"==> Built LexWiki in {out_dir}: {total_articles} articles, "
        f"{total_internal_links:,} internal links, {len(img_map)} images ({time.time()-t0:.1f}s)"
    )


if __name__ == "__main__":
    main()
