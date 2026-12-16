#!/usr/bin/env python3
"""
Real-Site Offline WARC Snapshot & Chromium Visual/Structural Diff Harness for LexWeb.

Pure Python 3 stdlib (zero pip dependencies!).

Modes:
  --record [--site SLUG] [--links N]
      Launches real headless Chromium via CDP (pure stdlib RFC 6455 WebSocket),
      loads each curated real-world site + up to N same-origin linked pages,
      records every fetched HTTP response (HTML, CSS, WOFF2/WOFF fonts, images,
      same-origin JS) into an ISO 28500 WARC/1.1 archive, and saves Chromium's
      1280x800 screenshot (.chromium.png) and DOM/visual ground truth (.chromium.json).

  --audit [--site SLUG]
      Replays each recorded WARC 100% offline in LexWeb (lexui-host + lexweb-shell
      --offline --ephemeral --warc ...), captures the rendered LexWeb screenshot
      (.lexweb.png) and full S-line layout tree via lexui-ctl inspect, verifies
      offline linked-page navigation inside the WARC, runs automated structural
      and visual diff audits (text coverage, raw HTML/CSS leakage detector,
      decoded images, clickable links, SVG canvases, non-white coverage,
      region luminance & color-band similarity), prints a Markdown diagnostic
      report, and saves audit_report.json.
"""

from __future__ import annotations

import argparse
import base64
import collections
import datetime
import gzip
import hashlib
import http.client
import json
import math
import os
import re
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
import zlib
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple

# ---------------------------------------------------------------------------
# Paths & Curated Real-World Sites
# ---------------------------------------------------------------------------

CORPUS_DIR = Path(__file__).resolve().parent
LEXWEB_DIR = CORPUS_DIR.parent
REPO_ROOT = LEXWEB_DIR.parent
DEFAULT_OUT_DIR = CORPUS_DIR / "real_snapshots"

USER_AGENT = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)

VIEWPORT_W = 1280
VIEWPORT_H = 800
DEFAULT_MAX_ASSET_BYTES = 2 * 1024 * 1024  # 2 MiB

DEFAULT_SITES: List[Dict[str, Any]] = [
    {
        "slug": "hacker-news",
        "url": "https://news.ycombinator.com",
        "link_patterns": [r"^/item\?id=\d+$", r"^/newest$"],
        "exclude_patterns": [r"login", r"vote", r"hide", r"fave", r"reply"],
    },
    {
        "slug": "wikipedia",
        "url": "https://en.wikipedia.org/wiki/Web_browser",
        "link_patterns": [r"^/wiki/[A-Za-z0-9_()%,.-]+$"],
        "exclude_patterns": [
            r"^/wiki/Main_Page$",
            r"^/wiki/(Special|File|Help|Wikipedia|Portal|Category|Talk|Template|User|Module):",
            r"action=",
        ],
    },
    {
        "slug": "bbc-news",
        "url": "https://www.bbc.com/news",
        "link_patterns": [r"^/news/articles/[a-z0-9]+", r"^/news/[a-z]+-[a-z0-9-]+"],
        "exclude_patterns": [r"/live/", r"/videos/", r"/av/", r"signin", r"account"],
    },
    {
        "slug": "lobsters",
        "url": "https://lobste.rs",
        "link_patterns": [r"^/s/[a-z0-9]+/", r"^/newest$"],
        "exclude_patterns": [r"/login", r"/u/", r"/t/", r"/filters"],
    },
    {
        "slug": "example",
        "url": "https://example.com",
        "link_patterns": [],
        "exclude_patterns": [],
    },
]

# Compact ad / analytics / tracker domain blocklist so snapshots stay clean & compact
BLOCKED_DOMAINS: Set[str] = {
    "doubleclick.net",
    "googlesyndication.com",
    "googleadservices.com",
    "google-analytics.com",
    "googletagmanager.com",
    "googletagservices.com",
    "adservice.google.com",
    "pagead2.googlesyndication.com",
    "connect.facebook.net",
    "facebook.com",
    "facebook.net",
    "scorecardresearch.com",
    "chartbeat.com",
    "chartbeat.net",
    "quantserve.com",
    "taboola.com",
    "outbrain.com",
    "amazon-adsystem.com",
    "criteo.com",
    "criteo.net",
    "rubiconproject.com",
    "pubmatic.com",
    "openx.net",
    "adsafeprotected.com",
    "moatads.com",
    "hotjar.com",
    "segment.io",
    "segment.com",
    "mixpanel.com",
    "newrelic.com",
    "nr-data.net",
    "sentry.io",
    "permutive.com",
    "piano.io",
    "tinypass.com",
    "optimizely.com",
    "bat.bing.com",
    "bing.com",
    "ads-twitter.com",
    "twitter.com",
    "tiktok.com",
    "snapchat.com",
    "casalemedia.com",
    "indexww.com",
    "adnxs.com",
    "demdex.net",
    "omtrdc.net",
    "2o7.net",
    "krxd.net",
    "bluekai.com",
    "branch.io",
    "cookielaw.org",
    "onetrust.com",
    "privacy-mgmt.com",
    "sourcepoint.com",
    "sp-prod.net",
    "dotmetrics.net",
    "imrworldwide.com",
    "comscore.com",
    "brandmetrics.com",
    "parsely.com",
    "a1.api.bbc.co.uk",
    "mybbc-analytics.files.bbci.co.uk",
    "logws.bbc.co.uk",
    "emp.bbc.co.uk",
    "emp.bbci.co.uk",
    "intake-analytics.wikimedia.org",
}

BLOCKED_URL_SUBSTRINGS: Tuple[str, ...] = (
    "/analytics",
    "/telemetry",
    "/beacon",
    "/pixel",
    "/collect?",
    "/eventlogging",
    "/ati?",
    "prebid",
    "gpt.js",
    "gtm.js",
    "fbevents.js",
    "fundingchoices",
    "cmp.",
    "centralnotice",
    "bannerloader",
    "optimizely",
    "toucanplayer",
    "dash.all",
)

SKIP_MEDIA_EXTS: Tuple[str, ...] = (
    ".mp4",
    ".webm",
    ".m3u8",
    ".mpd",
    ".ts",
    ".m4s",
    ".m4v",
    ".mov",
    ".avi",
    ".mp3",
    ".m4a",
    ".ogg",
    ".wav",
    ".flac",
)

# Raw HTML/CSS/JS leakage signatures in visible Text nodes
LEAK_PATTERNS: List[Tuple[str, re.Pattern[str]]] = [
    ("style_tag", re.compile(r"</?style\b", re.IGNORECASE)),
    ("script_tag", re.compile(r"</?script\b", re.IGNORECASE)),
    ("noscript_tag", re.compile(r"</?noscript\b", re.IGNORECASE)),
    ("details_tag", re.compile(r"</?details\b", re.IGNORECASE)),
    ("svg_tag", re.compile(r"</?svg\b", re.IGNORECASE)),
    ("html_tag", re.compile(r"<(?:div|span|img|meta|link|iframe|head|body|table|tr|td|template)\b[^>]*>", re.IGNORECASE)),
    ("doctype", re.compile(r"<!DOCTYPE\b", re.IGNORECASE)),
    ("css_at_rule", re.compile(r"@(?:media|keyframes|font-face|supports)\s*[\({]", re.IGNORECASE)),
    ("css_decl_block", re.compile(r"\.[a-zA-Z_-][a-zA-Z0-9_-]*\s*\{[^}]{8,}\}")),
    ("js_snippet", re.compile(r"\b(?:window\.__|document\.querySelector|addEventListener\s*\(|function\s*\([^)]*\)\s*\{)")),
]


# ---------------------------------------------------------------------------
# URL & Domain Helpers
# ---------------------------------------------------------------------------

def registrable_site(host: str) -> str:
    h = host.lower().strip().rstrip(".")
    if not h:
        return ""
    parts = h.split(".")
    if len(parts) <= 2:
        return h
    if len(parts[-1]) == 2 and parts[-2] in {"co", "com", "org", "net", "gov", "ac", "edu"}:
        return ".".join(parts[-3:])
    return ".".join(parts[-2:])


def is_same_site_family(url_host: str, page_host: str) -> bool:
    s1 = registrable_site(url_host)
    s2 = registrable_site(page_host)
    if not s1 or not s2:
        return False
    if s1 == s2:
        return True
    # Known first-party asset sister domains
    families = (
        {"bbc.com", "bbc.co.uk", "bbci.co.uk"},
        {"wikipedia.org", "wikimedia.org", "wikibooks.org"},
    )
    for fam in families:
        if s1 in fam and s2 in fam:
            return True
    return False


def is_blocked_url(url: str) -> bool:
    if not url or not (url.startswith("http://") or url.startswith("https://")):
        return True
    parsed = urllib.parse.urlsplit(url)
    host = (parsed.hostname or "").lower()
    if not host:
        return True
    parts = host.split(".")
    for i in range(len(parts)):
        cand = ".".join(parts[i:])
        if cand in BLOCKED_DOMAINS:
            return True
    low = url.lower()
    for sub in BLOCKED_URL_SUBSTRINGS:
        if sub in low:
            return True
    path_low = parsed.path.lower()
    for ext in SKIP_MEDIA_EXTS:
        if path_low.endswith(ext):
            return True
    return False


def classify_resource(mime: str, url: str) -> str:
    m = (mime or "").split(";")[0].strip().lower()
    path = urllib.parse.urlsplit(url).path.lower()
    if "html" in m or "xhtml" in m:
        return "html"
    if "css" in m or path.endswith(".css"):
        return "css"
    if "font" in m or path.endswith((".woff2", ".woff", ".ttf", ".otf", ".eot")):
        return "font"
    if m.startswith("image/") or path.endswith((".png", ".jpg", ".jpeg", ".webp", ".gif", ".svg", ".ico", ".avif")):
        return "image"
    if "javascript" in m or "ecmascript" in m or path.endswith(".js"):
        return "js"
    if m.startswith("video/") or m.startswith("audio/"):
        return "media"
    if "json" in m or path.endswith(".json"):
        return "json"
    return "other"


def should_keep_resource(
    url: str,
    mime: str,
    body_len: int,
    page_host: str,
    max_asset_bytes: int,
    is_document: bool = False,
) -> bool:
    if is_blocked_url(url):
        return False
    if body_len <= 0:
        return False
    if body_len > max_asset_bytes:
        return False
    kind = classify_resource(mime, url)
    if kind == "media":
        return False
    if is_document or kind == "html":
        return True
    if kind in ("css", "font", "image"):
        return True
    host = (urllib.parse.urlsplit(url).hostname or "").lower()
    if kind == "js":
        # Keep same-site JS (compact) and skip third-party JS bloat
        return is_same_site_family(host, page_host) and body_len <= min(max_asset_bytes, 512 * 1024)
    if kind == "json":
        return is_same_site_family(host, page_host) and body_len <= 256 * 1024
    return False


# ---------------------------------------------------------------------------
# Pure Python Stdlib RFC 6455 WebSocket Client & CDP Client
# ---------------------------------------------------------------------------

class WebSocketError(RuntimeError):
    pass


class StdlibWebSocket:
    """Minimal, complete RFC 6455 WebSocket client using only Python stdlib."""

    def __init__(self, ws_url: str, timeout: float = 15.0) -> None:
        parsed = urllib.parse.urlsplit(ws_url)
        if parsed.scheme != "ws":
            raise WebSocketError(f"Unsupported scheme: {ws_url}")
        host = parsed.hostname or "127.0.0.1"
        port = parsed.port or 80
        path = parsed.path or "/"
        if parsed.query:
            path += "?" + parsed.query

        self.sock = socket.create_connection((host, port), timeout=timeout)
        self.sock.settimeout(timeout)
        self._buf = bytearray()

        key = base64.b64encode(os.urandom(16)).decode("ascii")
        req = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n"
            f"\r\n"
        ).encode("ascii")
        self.sock.sendall(req)

        hdr = self._read_until(b"\r\n\r\n")
        status_line = hdr.split(b"\r\n", 1)[0].decode("latin-1", errors="replace")
        if " 101 " not in status_line:
            raise WebSocketError(f"WebSocket upgrade failed: {status_line}")

        expected_accept = base64.b64encode(
            hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode("ascii")).digest()
        ).decode("ascii")
        if expected_accept.encode("ascii") not in hdr:
            # Some DevTools builds lowercase header names; value itself is base64 case-sensitive
            raise WebSocketError("WebSocket Sec-WebSocket-Accept mismatch")

    def close(self) -> None:
        try:
            self._send_frame(0x8, b"")
        except Exception:
            pass
        try:
            self.sock.close()
        except Exception:
            pass

    def _read_exact(self, n: int) -> bytes:
        while len(self._buf) < n:
            chunk = self.sock.recv(max(65536, n - len(self._buf)))
            if not chunk:
                raise WebSocketError("WebSocket closed unexpectedly")
            self._buf.extend(chunk)
        out = bytes(self._buf[:n])
        del self._buf[:n]
        return out

    def _read_until(self, marker: bytes) -> bytes:
        while True:
            idx = self._buf.find(marker)
            if idx >= 0:
                end = idx + len(marker)
                out = bytes(self._buf[:end])
                del self._buf[:end]
                return out
            chunk = self.sock.recv(4096)
            if not chunk:
                raise WebSocketError("Connection closed during handshake")
            self._buf.extend(chunk)

    def _send_frame(self, opcode: int, payload: bytes) -> None:
        header = bytearray()
        header.append(0x80 | (opcode & 0x0F))
        n = len(payload)
        if n < 126:
            header.append(0x80 | n)
        elif n < 65536:
            header.append(0x80 | 126)
            header.extend(struct.pack("!H", n))
        else:
            header.append(0x80 | 127)
            header.extend(struct.pack("!Q", n))
        mask = os.urandom(4)
        header.extend(mask)
        masked = bytearray(payload)
        m0, m1, m2, m3 = mask[0], mask[1], mask[2], mask[3]
        for i in range(0, n, 4):
            masked[i] ^= m0
            if i + 1 < n:
                masked[i + 1] ^= m1
            if i + 2 < n:
                masked[i + 2] ^= m2
            if i + 3 < n:
                masked[i + 3] ^= m3
        self.sock.sendall(bytes(header) + bytes(masked))

    def send_text(self, text: str) -> None:
        self._send_frame(0x1, text.encode("utf-8"))

    def recv_text(self, timeout: Optional[float] = None) -> Optional[str]:
        old_to = self.sock.gettimeout()
        if timeout is not None:
            self.sock.settimeout(timeout)
        try:
            chunks: List[bytes] = []
            msg_opcode = None
            while True:
                try:
                    b0, b1 = self._read_exact(2)
                except socket.timeout:
                    if not chunks:
                        return None
                    raise
                fin = (b0 & 0x80) != 0
                opcode = b0 & 0x0F
                masked = (b1 & 0x80) != 0
                length = b1 & 0x7F
                if length == 126:
                    length = struct.unpack("!H", self._read_exact(2))[0]
                elif length == 127:
                    length = struct.unpack("!Q", self._read_exact(8))[0]
                mask_key = self._read_exact(4) if masked else b""
                payload = self._read_exact(length) if length > 0 else b""
                if masked and payload:
                    arr = bytearray(payload)
                    for i in range(len(arr)):
                        arr[i] ^= mask_key[i & 3]
                    payload = bytes(arr)

                if opcode == 0x9:  # Ping -> Pong
                    self._send_frame(0xA, payload)
                    continue
                if opcode == 0xA:  # Pong
                    continue
                if opcode == 0x8:  # Close
                    raise WebSocketError("WebSocket received Close frame")

                if opcode != 0x0:
                    msg_opcode = opcode
                chunks.append(payload)
                if fin:
                    full = b"".join(chunks)
                    if msg_opcode == 0x1:
                        return full.decode("utf-8", errors="replace")
                    return full.decode("utf-8", errors="replace")
        finally:
            self.sock.settimeout(old_to)


class CDPClient:
    """Chrome DevTools Protocol RPC + event collector over StdlibWebSocket."""

    def __init__(self, ws_url: str) -> None:
        self.ws = StdlibWebSocket(ws_url, timeout=20.0)
        self._next_id = 1
        self.events: List[Dict[str, Any]] = []

    def close(self) -> None:
        self.ws.close()

    def call(
        self,
        method: str,
        params: Optional[Dict[str, Any]] = None,
        timeout: float = 20.0,
    ) -> Dict[str, Any]:
        cid = self._next_id
        self._next_id += 1
        msg = {"id": cid, "method": method}
        if params:
            msg["params"] = params
        self.ws.send_text(json.dumps(msg))

        deadline = time.monotonic() + timeout
        while True:
            rem = deadline - time.monotonic()
            if rem <= 0:
                raise TimeoutError(f"CDP call {method} timed out after {timeout}s")
            raw = self.ws.recv_text(timeout=min(rem, 1.0))
            if raw is None:
                continue
            data = json.loads(raw)
            if data.get("id") == cid:
                if "error" in data:
                    raise RuntimeError(f"CDP {method} error: {data['error']}")
                return data.get("result", {})
            if "method" in data:
                self.events.append(data)

    def pump_events(self, wait_sec: float = 0.2) -> List[Dict[str, Any]]:
        deadline = time.monotonic() + wait_sec
        while time.monotonic() < deadline:
            rem = max(0.01, deadline - time.monotonic())
            try:
                raw = self.ws.recv_text(timeout=min(rem, 0.1))
            except WebSocketError:
                break
            if raw is None:
                continue
            data = json.loads(raw)
            if "method" in data:
                self.events.append(data)
        out = self.events
        self.events = []
        return out


# ---------------------------------------------------------------------------
# Headless Chromium Launcher
# ---------------------------------------------------------------------------

def find_chromium_binary(explicit: Optional[str] = None) -> str:
    cands = [explicit] if explicit else []
    cands += [
        "/usr/bin/chromium",
        "/usr/bin/chromium-browser",
        "/usr/bin/google-chrome",
        shutil.which("chromium") or "",
        shutil.which("google-chrome") or "",
    ]
    for c in cands:
        if c and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    raise FileNotFoundError("Could not find headless Chromium binary (tried /usr/bin/chromium)")


class HeadlessChromium:
    def __init__(self, chromium_bin: str) -> None:
        self.chromium_bin = chromium_bin
        self.user_data_dir = tempfile.mkdtemp(prefix="lexweb_cdp_")
        self.proc: Optional[subprocess.Popen[bytes]] = None
        self.debug_port: int = 0
        self._stderr_lines: List[str] = []
        self._port_event = threading.Event()

    def start(self) -> int:
        cmd = [
            self.chromium_bin,
            "--headless=new",
            "--disable-gpu",
            "--no-sandbox",
            "--disable-dev-shm-usage",
            "--disable-background-networking",
            "--disable-sync",
            "--metrics-recording-only",
            "--mute-audio",
            "--no-first-run",
            "--disable-default-apps",
            "--remote-debugging-port=0",
            f"--window-size={VIEWPORT_W},{VIEWPORT_H}",
            "--force-device-scale-factor=1",
            f"--user-data-dir={self.user_data_dir}",
            "about:blank",
        ]
        self.proc = subprocess.Popen(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
        )

        def _read_stderr() -> None:
            assert self.proc is not None and self.proc.stderr is not None
            for raw_line in self.proc.stderr:
                line = raw_line.decode("utf-8", errors="replace").strip()
                self._stderr_lines.append(line)
                m = re.search(r"DevTools listening on ws://127\.0\.0\.1:(\d+)/", line)
                if m:
                    self.debug_port = int(m.group(1))
                    self._port_event.set()

        t = threading.Thread(target=_read_stderr, daemon=True)
        t.start()

        if not self._port_event.wait(timeout=15.0):
            tail = "\n".join(self._stderr_lines[-10:])
            self.stop()
            raise RuntimeError(f"Chromium failed to emit DevTools port:\n{tail}")
        return self.debug_port

    def get_page_ws_url(self) -> str:
        for _ in range(30):
            try:
                conn = http.client.HTTPConnection("127.0.0.1", self.debug_port, timeout=3.0)
                conn.request("GET", "/json/list")
                resp = conn.getresponse()
                body = resp.read()
                conn.close()
                targets = json.loads(body.decode("utf-8"))
                for t in targets:
                    if t.get("type") == "page" and t.get("webSocketDebuggerUrl"):
                        return t["webSocketDebuggerUrl"]
            except Exception:
                pass
            time.sleep(0.1)
        raise RuntimeError(f"Could not locate page target on DevTools port {self.debug_port}")

    def stop(self) -> None:
        if self.proc is not None:
            try:
                self.proc.terminate()
                self.proc.wait(timeout=5)
            except Exception:
                try:
                    self.proc.kill()
                    self.proc.wait(timeout=2)
                except Exception:
                    pass
            self.proc = None
        shutil.rmtree(self.user_data_dir, ignore_errors=True)


# ---------------------------------------------------------------------------
# Pure Python Stdlib PNG Decoder / Encoder & PPM Reader
# ---------------------------------------------------------------------------

def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def read_png_rgb(path: Path) -> Tuple[int, int, bytes]:
    """Pure Python stdlib PNG decoder (8-bit color types 0, 2, 3, 4, 6 -> RGB bytes)."""
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"Not a PNG file: {path}")

    pos = 8
    width = height = bit_depth = color_type = interlace = 0
    plte: bytes = b""
    idat_parts: List[bytes] = []

    while pos + 8 <= len(data):
        length = struct.unpack("!I", data[pos : pos + 4])[0]
        ctype = data[pos + 4 : pos + 8]
        chunk = data[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            width, height, bit_depth, color_type, _comp, _filt, interlace = struct.unpack(
                "!IIBBBBB", chunk
            )
        elif ctype == b"PLTE":
            plte = chunk
        elif ctype == b"IDAT":
            idat_parts.append(chunk)
        elif ctype == b"IEND":
            break

    if bit_depth != 8 or interlace != 0:
        raise ValueError(f"Unsupported PNG format (bit_depth={bit_depth}, interlace={interlace})")

    bpp_map = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}
    if color_type not in bpp_map:
        raise ValueError(f"Unsupported PNG color_type={color_type}")
    bpp = bpp_map[color_type]
    stride = width * bpp

    raw = zlib.decompress(b"".join(idat_parts))
    prev = bytearray(stride)
    out = bytearray(width * height * 3)
    in_pos = 0
    out_pos = 0

    for _y in range(height):
        ftype = raw[in_pos]
        in_pos += 1
        row = bytearray(raw[in_pos : in_pos + stride])
        in_pos += stride

        if ftype == 1:  # Sub
            for i in range(bpp, stride):
                row[i] = (row[i] + row[i - bpp]) & 0xFF
        elif ftype == 2:  # Up
            for i in range(stride):
                row[i] = (row[i] + prev[i]) & 0xFF
        elif ftype == 3:  # Average
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + ((left + prev[i]) >> 1)) & 0xFF
        elif ftype == 4:  # Paeth
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                up = prev[i]
                ul = prev[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + _paeth(left, up, ul)) & 0xFF
        elif ftype != 0:
            raise ValueError(f"Unknown PNG filter {ftype}")

        if color_type == 2:  # RGB
            out[out_pos : out_pos + width * 3] = row
            out_pos += width * 3
        elif color_type == 6:  # RGBA -> RGB (alpha composite over white)
            for x in range(0, stride, 4):
                a = row[x + 3]
                if a == 255:
                    out[out_pos] = row[x]
                    out[out_pos + 1] = row[x + 1]
                    out[out_pos + 2] = row[x + 2]
                elif a == 0:
                    out[out_pos] = 255
                    out[out_pos + 1] = 255
                    out[out_pos + 2] = 255
                else:
                    inv = 255 - a
                    out[out_pos] = (row[x] * a + 255 * inv) // 255
                    out[out_pos + 1] = (row[x + 1] * a + 255 * inv) // 255
                    out[out_pos + 2] = (row[x + 2] * a + 255 * inv) // 255
                out_pos += 3
        elif color_type == 0:  # Grayscale
            for g in row:
                out[out_pos] = g
                out[out_pos + 1] = g
                out[out_pos + 2] = g
                out_pos += 3
        elif color_type == 4:  # Grayscale + Alpha
            for x in range(0, stride, 2):
                g = row[x]
                out[out_pos] = g
                out[out_pos + 1] = g
                out[out_pos + 2] = g
                out_pos += 3
        elif color_type == 3:  # Indexed PLTE
            for idx in row:
                p = idx * 3
                out[out_pos] = plte[p]
                out[out_pos + 1] = plte[p + 1]
                out[out_pos + 2] = plte[p + 2]
                out_pos += 3
        prev = row

    return width, height, bytes(out)


def read_ppm_p6(path: Path) -> Tuple[int, int, bytes]:
    """Reads binary P6 PPM captured by lexui-host --capture."""
    data = path.read_bytes()
    if not data.startswith(b"P6"):
        raise ValueError(f"Not a P6 PPM file: {path}")
    # Parse header tokens skipping comments
    idx = 2
    tokens: List[bytes] = []
    n = len(data)
    while len(tokens) < 3 and idx < n:
        while idx < n and data[idx] in b" \t\r\n":
            idx += 1
        if idx < n and data[idx] == ord("#"):
            while idx < n and data[idx] != ord("\n"):
                idx += 1
            continue
        start = idx
        while idx < n and data[idx] not in b" \t\r\n":
            idx += 1
        tokens.append(data[start:idx])
    if len(tokens) < 3:
        raise ValueError(f"Incomplete P6 header in {path}")
    w = int(tokens[0])
    h = int(tokens[1])
    # Single whitespace byte separates maxval from binary raster
    if idx < n and data[idx] in b" \t\r\n":
        idx += 1
    rgb = data[idx : idx + w * h * 3]
    if len(rgb) != w * h * 3:
        raise ValueError(f"Truncated P6 pixel data: got {len(rgb)}, expected {w * h * 3}")
    return w, h, rgb


def _png_chunk(ctype: bytes, payload: bytes) -> bytes:
    crc = zlib.crc32(ctype + payload) & 0xFFFFFFFF
    return struct.pack("!I", len(payload)) + ctype + payload + struct.pack("!I", crc)


def write_png_rgb(path: Path, width: int, height: int, rgb: bytes) -> None:
    """Encodes raw RGB bytes as a valid 8-bit RGB PNG using only Python stdlib."""
    ihdr = struct.pack("!IIBBBBB", width, height, 8, 2, 0, 0, 0)
    stride = width * 3
    raw_rows = bytearray()
    for y in range(height):
        raw_rows.append(0)  # Filter None
        off = y * stride
        raw_rows.extend(rgb[off : off + stride])
    compressed = zlib.compress(bytes(raw_rows), level=6)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", compressed)
        + _png_chunk(b"IEND", b"")
    )
    path.write_bytes(png)


def compute_image_metrics(
    width: int,
    height: int,
    rgb: bytes,
    crop: Optional[Tuple[int, int, int, int]] = None,
    grid_cols: int = 16,
    grid_rows: int = 10,
    bands: int = 8,
) -> Dict[str, Any]:
    """Computes fast visual coverage, color distribution, and region luminance grids."""
    if crop is not None:
        cx, cy, cw, ch = crop
        x0 = max(0, min(width - 1, cx))
        y0 = max(0, min(height - 1, cy))
        x1 = max(x0 + 1, min(width, cx + cw))
        y1 = max(y0 + 1, min(height, cy + ch))
    else:
        x0, y0, x1, y1 = 0, 0, width, height

    rw = max(1, x1 - x0)
    rh = max(1, y1 - y0)
    step_x = max(1, rw // 320)
    step_y = max(1, rh // 200)

    total = 0
    non_white = 0
    r_sum = g_sum = b_sum = 0
    y_sum = y_sq_sum = 0.0
    quant_counts: collections.Counter[Tuple[int, int, int]] = collections.Counter()

    grid_y_sum = [0.0] * (grid_cols * grid_rows)
    grid_cnt = [0] * (grid_cols * grid_rows)
    band_r = [0.0] * bands
    band_g = [0.0] * bands
    band_b = [0.0] * bands
    band_cnt = [0] * bands

    for y in range(y0, y1, step_y):
        gy = min(grid_rows - 1, ((y - y0) * grid_rows) // rh)
        bi = min(bands - 1, ((y - y0) * bands) // rh)
        row_off = y * width * 3
        for x in range(x0, x1, step_x):
            off = row_off + x * 3
            r = rgb[off]
            g = rgb[off + 1]
            b = rgb[off + 2]
            total += 1
            if r < 245 or g < 245 or b < 245:
                non_white += 1
            r_sum += r
            g_sum += g
            b_sum += b
            luma = 0.299 * r + 0.587 * g + 0.114 * b
            y_sum += luma
            y_sq_sum += luma * luma
            quant_counts[(r >> 4, g >> 4, b >> 4)] += 1

            gx = min(grid_cols - 1, ((x - x0) * grid_cols) // rw)
            gi = gy * grid_cols + gx
            grid_y_sum[gi] += luma
            grid_cnt[gi] += 1

            band_r[bi] += r
            band_g[bi] += g
            band_b[bi] += b
            band_cnt[bi] += 1

    if total == 0:
        return {
            "width": rw,
            "height": rh,
            "non_white_fraction": 0.0,
            "non_dominant_fraction": 0.0,
            "unique_quant_colors": 0,
            "luma_std": 0.0,
            "mean_rgb": [255, 255, 255],
            "grid_luma": [255.0] * (grid_cols * grid_rows),
            "band_rgb": [[255.0, 255.0, 255.0]] * bands,
        }

    dom_color, dom_count = quant_counts.most_common(1)[0]
    mean_y = y_sum / total
    var_y = max(0.0, (y_sq_sum / total) - (mean_y * mean_y))
    grid_luma = [
        round(grid_y_sum[i] / grid_cnt[i], 2) if grid_cnt[i] else 255.0
        for i in range(grid_cols * grid_rows)
    ]
    band_rgb = [
        [
            round(band_r[i] / band_cnt[i], 2) if band_cnt[i] else 255.0,
            round(band_g[i] / band_cnt[i], 2) if band_cnt[i] else 255.0,
            round(band_b[i] / band_cnt[i], 2) if band_cnt[i] else 255.0,
        ]
        for i in range(bands)
    ]

    return {
        "width": rw,
        "height": rh,
        "non_white_fraction": round(non_white / total, 4),
        "non_dominant_fraction": round(1.0 - (dom_count / total), 4),
        "dominant_rgb_approx": [dom_color[0] * 16 + 8, dom_color[1] * 16 + 8, dom_color[2] * 16 + 8],
        "unique_quant_colors": len(quant_counts),
        "luma_std": round(math.sqrt(var_y), 2),
        "mean_rgb": [int(r_sum / total), int(g_sum / total), int(b_sum / total)],
        "grid_luma": grid_luma,
        "band_rgb": band_rgb,
    }


def compare_visual_metrics(lx: Dict[str, Any], ch: Dict[str, Any]) -> Dict[str, float]:
    gl1 = lx.get("grid_luma", [])
    gl2 = ch.get("grid_luma", [])
    if gl1 and len(gl1) == len(gl2):
        luma_diff = sum(abs(a - b) for a, b in zip(gl1, gl2)) / (len(gl1) * 255.0)
        luma_sim = max(0.0, 1.0 - luma_diff)
    else:
        luma_sim = 0.0

    b1 = lx.get("band_rgb", [])
    b2 = ch.get("band_rgb", [])
    if b1 and len(b1) == len(b2):
        rgb_diffs = []
        for c1, c2 in zip(b1, b2):
            rgb_diffs.append((abs(c1[0] - c2[0]) + abs(c1[1] - c2[1]) + abs(c1[2] - c2[2])) / (3.0 * 255.0))
        band_sim = max(0.0, 1.0 - (sum(rgb_diffs) / len(rgb_diffs)))
    else:
        band_sim = 0.0

    overall = 0.5 * luma_sim + 0.5 * band_sim
    return {
        "region_luma_similarity": round(luma_sim, 4),
        "color_band_similarity": round(band_sim, 4),
        "visual_similarity": round(overall, 4),
    }


# ---------------------------------------------------------------------------
# ISO 28500 WARC/1.1 Writer & Verifier
# ---------------------------------------------------------------------------

HTTP_REASONS = {
    200: "OK",
    201: "Created",
    204: "No Content",
    206: "Partial Content",
    301: "Moved Permanently",
    302: "Found",
    304: "Not Modified",
    404: "Not Found",
}


def build_http_response_payload(
    status: int,
    status_text: str,
    headers: Dict[str, str],
    body: bytes,
    fallback_mime: str = "application/octet-stream",
    compress_text: bool = True,
) -> bytes:
    reason = (status_text or HTTP_REASONS.get(status, "OK")).strip() or "OK"
    lines = [f"HTTP/1.1 {status} {reason}"]

    ct_val = fallback_mime
    has_ct = False
    for k, v in headers.items():
        if not k or k.startswith(":"):
            continue
        low = k.lower().strip()
        # Bodies returned by CDP Network.getResponseBody are already decoded;
        # strip Content-Encoding / Transfer-Encoding and rewrite exact Content-Length.
        if low in (
            "content-encoding",
            "transfer-encoding",
            "content-length",
            "connection",
            "keep-alive",
            "alt-svc",
            "report-to",
            "nel",
            "set-cookie",
        ):
            continue
        clean_v = re.sub(r"[\r\n]+", " ", str(v)).strip()
        if low == "content-type":
            has_ct = True
            ct_val = clean_v
        lines.append(f"{k.strip()}: {clean_v}")

    if not has_ct:
        lines.append(f"Content-Type: {fallback_mime}")

    # Gzip-compress large text/HTML/CSS/JS/SVG payloads so WARCs stay crisp (~0.5-2 MiB)
    # while remaining 100% ISO 28500 compliant and natively decoded by LexWeb's net_broker.
    out_body = body
    ct_low = ct_val.lower()
    is_compressible = (
        ct_low.startswith("text/")
        or "javascript" in ct_low
        or "json" in ct_low
        or "svg+xml" in ct_low
        or "xml" in ct_low
    )
    if compress_text and is_compressible and len(body) >= 4096:
        gz = gzip.compress(body, compresslevel=6, mtime=0)
        if len(gz) * 100 < len(body) * 85:
            out_body = gz
            lines.append("Content-Encoding: gzip")

    lines.append(f"Content-Length: {len(out_body)}")

    head = ("\r\n".join(lines) + "\r\n\r\n").encode("latin-1", errors="replace")
    return head + out_body


def write_warc_archive(
    out_path: Path,
    primary_url: str,
    records: List[Dict[str, Any]],
    site_slug: str,
) -> Dict[str, Any]:
    """
    Writes an ISO 28500 WARC/1.1 archive compatible with LexWeb's zero-copy
    `parseWarcBytes` in lexweb/net/net_broker.lxl.
    Guarantees the primary document URL is the VERY FIRST `response` record.
    """
    now_iso = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    # Deduplicate by exact URL while keeping primary_url first
    by_url: Dict[str, Dict[str, Any]] = {}
    order: List[str] = []
    for rec in records:
        u = rec["url"]
        if u not in by_url:
            by_url[u] = rec
            order.append(u)
        else:
            # Prefer larger / 200 response if duplicated
            prev = by_url[u]
            if rec["status"] == 200 and (prev["status"] != 200 or len(rec["body"]) > len(prev["body"])):
                by_url[u] = rec

    if primary_url in by_url:
        order = [primary_url] + [u for u in order if u != primary_url]

    chunks: List[bytes] = []

    # 1. warcinfo record (valid ISO 28500 header)
    info_body = (
        f"software: LexWeb snapshot_real.py (Chromium CDP)\r\n"
        f"format: WARC File Format 1.1\r\n"
        f"conformsTo: http://bibnum.bnf.fr/WARC/WARC_ISO_28500_version1-1_latestdraft.pdf\r\n"
        f"siteSlug: {site_slug}\r\n"
        f"primaryUri: {primary_url}\r\n"
    ).encode("utf-8")
    info_hdr = (
        f"WARC/1.1\r\n"
        f"WARC-Type: warcinfo\r\n"
        f"WARC-Record-ID: <urn:uuid:{uuid.uuid4()}>\r\n"
        f"WARC-Date: {now_iso}\r\n"
        f"WARC-Filename: {out_path.name}\r\n"
        f"Content-Type: application/warc-fields\r\n"
        f"Content-Length: {len(info_body)}\r\n"
        f"\r\n"
    ).encode("ascii")
    chunks.append(info_hdr + info_body + b"\r\n\r\n")

    # 2. response records (primary document MUST be first)
    by_kind: collections.Counter[str] = collections.Counter()
    written_count = 0
    for u in order:
        rec = by_url[u]
        payload = build_http_response_payload(
            status=rec["status"],
            status_text=rec.get("status_text", "OK"),
            headers=rec.get("headers", {}),
            body=rec["body"],
            fallback_mime=rec.get("mime", "application/octet-stream"),
        )
        warc_hdr = (
            f"WARC/1.1\r\n"
            f"WARC-Type: response\r\n"
            f"WARC-Record-ID: <urn:uuid:{uuid.uuid4()}>\r\n"
            f"WARC-Date: {now_iso}\r\n"
            f"WARC-Target-URI: {u}\r\n"
            f"Content-Type: application/http; msgtype=response\r\n"
            f"Content-Length: {len(payload)}\r\n"
            f"\r\n"
        ).encode("utf-8")
        chunks.append(warc_hdr + payload + b"\r\n\r\n")
        written_count += 1
        by_kind[classify_resource(rec.get("mime", ""), u)] += 1

    out_path.parent.mkdir(parents=True, exist_ok=True)
    raw_bytes = b"".join(chunks)
    out_path.write_bytes(raw_bytes)

    # Verify with strict ISO 28500 WARC/1.1 parser matching net_broker.lxl
    verified = verify_warc_file(out_path)
    return {
        "warc_path": str(out_path),
        "warc_bytes": len(raw_bytes),
        "record_count": written_count,
        "verified_responses": verified["response_count"],
        "first_response_uri": verified["first_uri"],
        "by_kind": dict(by_kind),
    }


def verify_warc_file(path: Path) -> Dict[str, Any]:
    """Mirrors lexweb/net/net_broker.lxl parseWarcBytes to guarantee zero-error replay."""
    raw = path.read_bytes()
    total = len(raw)
    pos = 0
    resp_uris: List[str] = []
    while pos < total:
        while pos < total and raw[pos] in (13, 10, 32, 9):
            pos += 1
        if pos >= total:
            break
        sig = raw.find(b"WARC/1.1\r\n", pos)
        if sig < 0:
            break
        hdr_end = raw.find(b"\r\n\r\n", sig)
        if hdr_end < 0:
            raise ValueError(f"WARC unterminated header at {sig}")
        hdr_text = raw[sig + 10 : hdr_end].decode("utf-8", errors="replace")
        wtype = ""
        uri = ""
        clen = -1
        for line in hdr_text.split("\r\n"):
            if ":" in line:
                k, v = line.split(":", 1)
                kl = k.strip().lower()
                vs = v.strip()
                if kl == "warc-type":
                    wtype = vs.lower()
                elif kl == "warc-target-uri":
                    uri = vs
                elif kl == "content-length":
                    clen = int(vs)
        if clen < 0:
            raise ValueError(f"WARC missing Content-Length at {sig}")
        p_start = hdr_end + 4
        p_end = p_start + clen
        if p_end > total:
            raise ValueError(f"WARC truncated record at {sig}")
        if wtype == "response":
            http_hdr_end = raw.find(b"\r\n\r\n", p_start, p_end)
            if http_hdr_end < 0:
                raise ValueError(f"WARC missing HTTP header terminator for {uri}")
            resp_uris.append(uri)
        pos = p_end
    return {
        "response_count": len(resp_uris),
        "first_uri": resp_uris[0] if resp_uris else "",
    }


# ---------------------------------------------------------------------------
# Real Headless Chromium CDP Recording Pipeline
# ---------------------------------------------------------------------------

EXTRACT_DOM_JS = r"""
(() => {
  const norm = s => (s || '').replace(/\s+/g, ' ').trim();
  const body = document.body || document.documentElement;
  const rawText = body ? (body.innerText || body.textContent || '') : '';
  const cleanText = norm(rawText);
  const words = cleanText ? cleanText.split(' ').filter(Boolean) : [];

  const isVisible = el => {
    if (!el || !el.getBoundingClientRect) return false;
    const cs = getComputedStyle(el);
    if (cs.display === 'none' || cs.visibility === 'hidden' || parseFloat(cs.opacity) === 0) return false;
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  };

  // Background color
  const parseRgb = s => {
    if (!s) return null;
    const m = s.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([0-9.]+))?\)/);
    if (!m) return null;
    const a = m[4] !== undefined ? parseFloat(m[4]) : 1.0;
    if (a < 0.05) return null;
    return [parseInt(m[1], 10), parseInt(m[2], 10), parseInt(m[3], 10)];
  };
  let bgRgb = parseRgb(body ? getComputedStyle(body).backgroundColor : '')
           || parseRgb(document.documentElement ? getComputedStyle(document.documentElement).backgroundColor : '')
           || [255, 255, 255];

  // Visible <img>
  const imgs = [];
  let visImgCount = 0;
  let vpImgCount = 0;
  const imgSrcs = [];
  for (const im of document.querySelectorAll('img')) {
    const r = im.getBoundingClientRect();
    const loaded = im.complete && im.naturalWidth > 0 && im.naturalHeight > 0;
    const src = im.currentSrc || im.src || '';
    if (src && src.startsWith('http')) imgSrcs.push(src);
    if (loaded && isVisible(im)) {
      visImgCount++;
      const inVp = r.bottom > 0 && r.top < window.innerHeight && r.right > 0 && r.left < window.innerWidth;
      if (inVp) vpImgCount++;
      if (imgs.length < 50) {
        imgs.push({
          src: src.slice(0, 300),
          alt: norm(im.alt || '').slice(0, 80),
          x: Math.round(r.left),
          y: Math.round(r.top),
          w: Math.round(r.width),
          h: Math.round(r.height),
          naturalWidth: im.naturalWidth,
          naturalHeight: im.naturalHeight,
          inViewport: inVp
        });
      }
    }
  }

  // Visible <a> links + candidate same-origin links
  let visLinkCount = 0;
  const links = [];
  const seenHref = new Set();
  for (const a of document.querySelectorAll('a[href]')) {
    if (!isVisible(a)) continue;
    visLinkCount++;
    const href = a.href || '';
    if (!href || !href.startsWith('http') || seenHref.has(href)) continue;
    seenHref.add(href);
    const r = a.getBoundingClientRect();
    if (links.length < 200) {
      links.push({
        href: href,
        text: norm(a.innerText || a.textContent || '').slice(0, 120),
        y: Math.round(r.top)
      });
    }
  }

  // Visible <svg>
  let svgCount = 0;
  for (const s of document.querySelectorAll('svg')) {
    if (isVisible(s)) svgCount++;
  }

  // Stylesheet hrefs (for fallback check)
  const cssHrefs = [];
  for (const l of document.querySelectorAll('link[rel~="stylesheet"][href]')) {
    if (l.href && l.href.startsWith('http')) cssHrefs.push(l.href);
  }

  // Top 30 semantic bounding boxes
  const semSel = 'header, nav, main, article, section, aside, footer, h1, h2, h3, table, form, ul, p';
  const semBoxes = [];
  for (const el of document.querySelectorAll(semSel)) {
    if (!isVisible(el)) continue;
    const r = el.getBoundingClientRect();
    if (r.width < 10 || r.height < 8) continue;
    semBoxes.push({
      tag: el.tagName.toLowerCase(),
      id: (el.id || '').slice(0, 48),
      cls: (typeof el.className === 'string' ? el.className : '').slice(0, 64),
      text_sample: norm(el.innerText || '').slice(0, 90),
      x: Math.round(r.left),
      y: Math.round(r.top),
      w: Math.round(r.width),
      h: Math.round(r.height)
    });
    if (semBoxes.length >= 30) break;
  }

  return {
    final_url: location.href,
    title: document.title || '',
    visible_text_sample: cleanText.slice(0, 2000),
    visible_text_chars: cleanText.length,
    visible_text_words: words.length,
    visible_img_count: visImgCount,
    in_viewport_img_count: vpImgCount,
    visible_imgs: imgs,
    visible_link_count: visLinkCount,
    candidate_links: links,
    svg_count: svgCount,
    css_hrefs: cssHrefs.slice(0, 40),
    img_srcs: imgSrcs.slice(0, 80),
    semantic_boxes: semBoxes,
    background_rgb: bgRgb
  };
})()
"""


def _navigate_and_capture_responses(
    cdp: CDPClient,
    url: str,
    page_host: str,
    max_asset_bytes: int,
    wait_load_sec: float = 18.0,
    quiet_sec: float = 1.4,
) -> Tuple[str, List[Dict[str, Any]]]:
    """
    Navigates Chromium to `url`, waits for load + network quiet, and calls
    Network.getResponseBody for every finished response before returning.
    Returns (final_url, list_of_records).
    """
    # Clear stale events
    cdp.pump_events(0.05)

    req_info: Dict[str, Dict[str, Any]] = {}
    redirect_aliases: Dict[str, List[str]] = collections.defaultdict(list)
    finished_ids: List[str] = []
    inflight: Set[str] = set()
    load_fired = False
    last_activity = time.monotonic()

    cdp.call("Page.navigate", {"url": url}, timeout=20.0)
    start = time.monotonic()

    while True:
        now = time.monotonic()
        elapsed = now - start
        events = cdp.pump_events(0.15)
        for ev in events:
            m = ev.get("method")
            p = ev.get("params", {})
            if m == "Page.loadEventFired":
                load_fired = True
                last_activity = time.monotonic()
            elif m == "Network.requestWillBeSent":
                rid = p.get("requestId", "")
                req_url = p.get("request", {}).get("url", "")
                redir = p.get("redirectResponse")
                if redir and redir.get("url"):
                    redirect_aliases[rid].append(redir["url"])
                if rid and req_url:
                    entry = req_info.setdefault(rid, {"req_url": req_url})
                    entry["req_url"] = req_url
                    entry["resource_type"] = p.get("type", "")
                    inflight.add(rid)
                    last_activity = time.monotonic()
            elif m == "Network.responseReceived":
                rid = p.get("requestId", "")
                resp = p.get("response", {})
                if rid:
                    entry = req_info.setdefault(rid, {})
                    entry["resp_url"] = resp.get("url", entry.get("req_url", ""))
                    entry["status"] = int(resp.get("status", 0))
                    entry["status_text"] = str(resp.get("statusText", ""))
                    entry["headers"] = dict(resp.get("headers", {}) or {})
                    entry["mime"] = str(resp.get("mimeType", ""))
                    entry["resource_type"] = p.get("type", entry.get("resource_type", ""))
                    last_activity = time.monotonic()
            elif m == "Network.loadingFinished":
                rid = p.get("requestId", "")
                if rid:
                    inflight.discard(rid)
                    finished_ids.append(rid)
                    last_activity = time.monotonic()
            elif m == "Network.loadingFailed":
                rid = p.get("requestId", "")
                inflight.discard(rid)
                last_activity = time.monotonic()

        if load_fired and (time.monotonic() - last_activity) >= quiet_sec:
            break
        if load_fired and elapsed >= 12.0:
            break
        if elapsed >= wait_load_sec:
            break

    # Wait briefly for web fonts & layout settle
    try:
        cdp.call(
            "Runtime.evaluate",
            {
                "expression": "Promise.race([document.fonts.ready, new Promise(r => setTimeout(r, 1200))])",
                "awaitPromise": True,
                "returnByValue": True,
            },
            timeout=5.0,
        )
    except Exception:
        pass
    # Drain any late font/image loads triggered by fonts.ready
    for ev in cdp.pump_events(0.4):
        m = ev.get("method")
        p = ev.get("params", {})
        if m == "Network.responseReceived":
            rid = p.get("requestId", "")
            resp = p.get("response", {})
            if rid:
                entry = req_info.setdefault(rid, {})
                entry["resp_url"] = resp.get("url", entry.get("req_url", ""))
                entry["status"] = int(resp.get("status", 0))
                entry["status_text"] = str(resp.get("statusText", ""))
                entry["headers"] = dict(resp.get("headers", {}) or {})
                entry["mime"] = str(resp.get("mimeType", ""))
                entry["resource_type"] = p.get("type", entry.get("resource_type", ""))
        elif m == "Network.loadingFinished":
            rid = p.get("requestId", "")
            if rid:
                finished_ids.append(rid)

    # Determine final navigated URL
    final_url = url
    try:
        r_loc = cdp.call(
            "Runtime.evaluate",
            {"expression": "location.href", "returnByValue": True},
            timeout=5.0,
        )
        val = r_loc.get("result", {}).get("value")
        if isinstance(val, str) and val.startswith("http"):
            final_url = val
    except Exception:
        pass

    # Fetch bodies via Network.getResponseBody BEFORE navigating away
    captured: List[Dict[str, Any]] = []
    seen_rids: Set[str] = set()
    for rid in finished_ids:
        if rid in seen_rids:
            continue
        seen_rids.add(rid)
        info = req_info.get(rid)
        if not info:
            continue
        resp_url = info.get("resp_url") or info.get("req_url") or ""
        status = int(info.get("status", 0))
        if status < 200 or status >= 300:
            continue
        mime = info.get("mime", "")
        is_doc = (info.get("resource_type") == "Document") or (resp_url == final_url)
        if not is_doc and is_blocked_url(resp_url):
            continue
        try:
            body_res = cdp.call("Network.getResponseBody", {"requestId": rid}, timeout=8.0)
        except Exception:
            continue
        raw_str = body_res.get("body", "")
        if body_res.get("base64Encoded"):
            body_bytes = base64.b64decode(raw_str)
        else:
            body_bytes = raw_str.encode("utf-8")

        if not should_keep_resource(
            resp_url, mime, len(body_bytes), page_host, max_asset_bytes, is_document=is_doc
        ):
            continue

        rec = {
            "url": resp_url,
            "status": status,
            "status_text": info.get("status_text", "OK"),
            "headers": info.get("headers", {}),
            "mime": mime,
            "body": body_bytes,
        }
        captured.append(rec)

        # Also alias any 3xx redirect source URLs to the final 200 payload so offline replay never breaks on redirects
        for alias_url in redirect_aliases.get(rid, []):
            if alias_url and alias_url != resp_url and not is_blocked_url(alias_url):
                captured.append(
                    {
                        "url": alias_url,
                        "status": status,
                        "status_text": info.get("status_text", "OK"),
                        "headers": info.get("headers", {}),
                        "mime": mime,
                        "body": body_bytes,
                    }
                )

    return final_url, captured


def _fallback_fetch_missing_assets(
    urls: List[str],
    already_captured: Set[str],
    page_host: str,
    max_asset_bytes: int,
    limit: int = 25,
) -> List[Dict[str, Any]]:
    """
    Fetches any visible <img> or <link rel=stylesheet> URLs that Chromium served
    without a Network.getResponseBody payload (e.g. lazy images or memory cache).
    """
    out: List[Dict[str, Any]] = []
    fetched = 0
    for u in urls:
        if fetched >= limit:
            break
        if u in already_captured or is_blocked_url(u):
            continue
        already_captured.add(u)
        try:
            req = urllib.request.Request(u, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(req, timeout=5.0) as resp:
                ct = resp.headers.get("Content-Type", "application/octet-stream")
                body = resp.read(max_asset_bytes + 1)
                if len(body) > max_asset_bytes or len(body) == 0:
                    continue
                if not should_keep_resource(u, ct, len(body), page_host, max_asset_bytes):
                    continue
                hdrs = {k: v for k, v in resp.headers.items()}
                out.append(
                    {
                        "url": u,
                        "status": resp.status,
                        "status_text": resp.reason or "OK",
                        "headers": hdrs,
                        "mime": ct.split(";")[0].strip(),
                        "body": body,
                    }
                )
                fetched += 1
        except Exception:
            continue
    return out


def select_linked_urls(
    primary_url: str,
    candidate_links: List[Dict[str, Any]],
    site_cfg: Dict[str, Any],
    max_links: int,
) -> List[str]:
    if max_links <= 0:
        return []
    p_split = urllib.parse.urlsplit(primary_url)
    p_origin = (p_split.scheme.lower(), (p_split.hostname or "").lower(), p_split.port)
    p_norm = urllib.parse.urlunsplit((p_split.scheme, p_split.netloc, p_split.path, p_split.query, ""))

    pref_res = [re.compile(pat) for pat in site_cfg.get("link_patterns", [])]
    excl_res = [re.compile(pat, re.IGNORECASE) for pat in site_cfg.get("exclude_patterns", [])]

    preferred: List[str] = []
    fallback: List[str] = []
    seen: Set[str] = {p_norm, p_norm.rstrip("/"), p_norm + "/"}

    for item in candidate_links:
        href = item.get("href", "")
        if not href:
            continue
        sp = urllib.parse.urlsplit(href)
        origin = (sp.scheme.lower(), (sp.hostname or "").lower(), sp.port)
        if origin != p_origin:
            continue
        clean = urllib.parse.urlunsplit((sp.scheme, sp.netloc, sp.path or "/", sp.query, ""))
        if clean in seen or clean.rstrip("/") in seen:
            continue
        rel = (sp.path or "/") + (("?" + sp.query) if sp.query else "")
        low_path = (sp.path or "").lower()
        if any(low_path.endswith(ext) for ext in (".png", ".jpg", ".jpeg", ".gif", ".pdf", ".xml", ".rss", ".json", ".zip")):
            continue
        if any(er.search(rel) for er in excl_res):
            continue
        seen.add(clean)
        if pref_res and any(pr.search(rel) for pr in pref_res):
            preferred.append(clean)
        elif len(item.get("text", "")) >= 6:
            fallback.append(clean)

    chosen = preferred[:max_links]
    if len(chosen) < max_links and not pref_res:
        chosen.extend(fallback[: max_links - len(chosen)])
    elif len(chosen) < max_links and len(preferred) == 0:
        chosen.extend(fallback[: max_links - len(chosen)])
    return chosen


def record_site(
    site_cfg: Dict[str, Any],
    out_dir: Path,
    chromium_bin: str,
    num_links: int = 1,
    max_asset_bytes: int = DEFAULT_MAX_ASSET_BYTES,
) -> Dict[str, Any]:
    slug = site_cfg["slug"]
    initial_url = site_cfg["url"]
    page_host = (urllib.parse.urlsplit(initial_url).hostname or "").lower()
    print(f"\n[record] === {slug} ({initial_url}) ===", flush=True)

    chrome = HeadlessChromium(chromium_bin)
    chrome.start()
    cdp: Optional[CDPClient] = None
    try:
        ws_url = chrome.get_page_ws_url()
        cdp = CDPClient(ws_url)
        cdp.call("Page.enable")
        cdp.call("Network.enable", {"maxTotalBufferSize": 64 * 1024 * 1024, "maxResourceBufferSize": 16 * 1024 * 1024})
        cdp.call("Runtime.enable")
        cdp.call("Network.setCacheDisabled", {"cacheDisabled": True})
        cdp.call("Network.setUserAgentOverride", {"userAgent": USER_AGENT})
        cdp.call(
            "Emulation.setDeviceMetricsOverride",
            {
                "width": VIEWPORT_W,
                "height": VIEWPORT_H,
                "deviceScaleFactor": 1,
                "mobile": False,
            },
        )

        # 1. Load primary page (retry on transient 503 / rate-limit responses like HN)
        primary_url = initial_url
        all_records: List[Dict[str, Any]] = []
        for attempt in range(3):
            primary_url, all_records = _navigate_and_capture_responses(
                cdp, initial_url, page_host, max_asset_bytes
            )
            has_primary_200 = any(
                r["url"] == primary_url and r["status"] == 200 and len(r["body"]) > 100
                for r in all_records
            )
            if has_primary_200:
                break
            if attempt < 2:
                print(
                    f"  primary attempt {attempt + 1} missed 200 HTML for {primary_url} "
                    f"(likely transient 503/rate-limit), retrying in 2.5s...",
                    flush=True,
                )
                time.sleep(2.5)
        if not any(r["url"] == primary_url and r["status"] == 200 for r in all_records):
            raise RuntimeError(f"Primary document {primary_url} did not return HTTP 200 after 3 attempts")
        print(f"  primary loaded: {primary_url} ({len(all_records)} responses)", flush=True)

        # Ensure initial_url alias exists if redirected (e.g. without trailing slash)
        if primary_url != initial_url:
            for rec in list(all_records):
                if rec["url"] == primary_url:
                    all_records.append(dict(rec, url=initial_url))
                    break

        # 2. Extract Chromium DOM ground truth on primary page
        dom_res = cdp.call(
            "Runtime.evaluate",
            {"expression": EXTRACT_DOM_JS, "returnByValue": True},
            timeout=15.0,
        )
        dom_data = dom_res.get("result", {}).get("value") or {}
        if not isinstance(dom_data, dict):
            dom_data = {}

        # Fallback fetch any visible <img> or CSS URLs missing from CDP capture
        captured_set = {r["url"] for r in all_records}
        needed_assets = list(dom_data.get("css_hrefs", [])) + [
            im["src"] for im in dom_data.get("visible_imgs", []) if im.get("src")
        ]
        extra = _fallback_fetch_missing_assets(needed_assets, captured_set, page_host, max_asset_bytes)
        if extra:
            print(f"  fallback fetched {len(extra)} missing visible CSS/img assets", flush=True)
            all_records.extend(extra)

        # 3. Capture real 1280x800 Chromium PNG screenshot of primary page
        shot = cdp.call("Page.captureScreenshot", {"format": "png"}, timeout=20.0)
        png_bytes = base64.b64decode(shot["data"])
        out_dir.mkdir(parents=True, exist_ok=True)
        png_path = out_dir / f"{slug}.chromium.png"
        png_path.write_bytes(png_bytes)

        # Compute visual metrics from Chromium screenshot
        pw, ph, prgb = read_png_rgb(png_path)
        vis_metrics = compute_image_metrics(pw, ph, prgb)

        # 4. Select & record up to N same-origin linked pages into the SAME WARC
        chosen_links = select_linked_urls(
            primary_url, dom_data.get("candidate_links", []), site_cfg, num_links
        )
        linked_pages: List[Dict[str, Any]] = []
        for lurl in chosen_links:
            print(f"  recording linked page: {lurl}", flush=True)
            try:
                l_final, l_recs = _navigate_and_capture_responses(
                    cdp, lurl, page_host, max_asset_bytes, wait_load_sec=14.0, quiet_sec=1.0
                )
                # Ensure the exact href from the primary page is indexed in the WARC
                if l_final != lurl:
                    for r in list(l_recs):
                        if r["url"] == l_final:
                            l_recs.append(dict(r, url=lurl))
                            break
                l_dom_res = cdp.call(
                    "Runtime.evaluate",
                    {
                        "expression": (
                            "(() => ({title: document.title || '', "
                            "words: ((document.body && document.body.innerText) || '').trim().split(/\\s+/).filter(Boolean).length}))()"
                        ),
                        "returnByValue": True,
                    },
                    timeout=8.0,
                )
                l_dom = l_dom_res.get("result", {}).get("value") or {}
                all_records.extend(l_recs)
                linked_pages.append(
                    {
                        "url": lurl,
                        "final_url": l_final,
                        "title": l_dom.get("title", ""),
                        "visible_text_words": int(l_dom.get("words", 0)),
                        "responses_captured": len(l_recs),
                    }
                )
                print(
                    f"    linked ok: \"{l_dom.get('title', '')[:60]}\" "
                    f"({l_dom.get('words', 0)} words, {len(l_recs)} responses)",
                    flush=True,
                )
            except Exception as exc:
                print(f"    linked page failed ({lurl}): {exc}", flush=True)

        # 5. Write ISO 28500 WARC/1.1 archive (primary_url strictly first!)
        warc_path = out_dir / f"{slug}.warc"
        warc_stats = write_warc_archive(warc_path, primary_url, all_records, slug)

        # 6. Write <slug>.chromium.json
        meta = {
            "slug": slug,
            "recorded_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "initial_url": initial_url,
            "primary_url": primary_url,
            "linked_urls": [lp["url"] for lp in linked_pages],
            "linked_pages": linked_pages,
            "viewport": {"width": pw, "height": ph},
            "title": dom_data.get("title", ""),
            "visible_text_sample": dom_data.get("visible_text_sample", ""),
            "visible_text_chars": int(dom_data.get("visible_text_chars", 0)),
            "visible_text_words": int(dom_data.get("visible_text_words", 0)),
            "visible_img_count": int(dom_data.get("visible_img_count", 0)),
            "in_viewport_img_count": int(dom_data.get("in_viewport_img_count", 0)),
            "visible_imgs": dom_data.get("visible_imgs", []),
            "visible_link_count": int(dom_data.get("visible_link_count", 0)),
            "svg_count": int(dom_data.get("svg_count", 0)),
            "semantic_boxes": dom_data.get("semantic_boxes", []),
            "background_rgb": dom_data.get("background_rgb", [255, 255, 255]),
            "non_white_fraction": vis_metrics["non_white_fraction"],
            "visual_metrics": vis_metrics,
            "warc_stats": warc_stats,
        }
        json_path = out_dir / f"{slug}.chromium.json"
        json_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")

        print(
            f"  SAVED {slug}: warc={warc_stats['warc_bytes'] / 1024:.1f} KiB "
            f"({warc_stats['record_count']} recs: {warc_stats['by_kind']}), "
            f"png={len(png_bytes) / 1024:.1f} KiB, "
            f"imgs={meta['visible_img_count']}, links={meta['visible_link_count']}, "
            f"linked_pages={len(linked_pages)}, non_white={vis_metrics['non_white_fraction']*100:.1f}%",
            flush=True,
        )
        return meta
    finally:
        if cdp is not None:
            cdp.close()
        chrome.stop()


# ---------------------------------------------------------------------------
# LexUI `inspect` S-Line Layout Tree Parser
# ---------------------------------------------------------------------------

RE_WINDOW = re.compile(
    r'^WINDOW\s+\d+\s+"(.*)"\s+(\d+)x(\d+)pt\s+scale=([0-9.]+)'
)
RE_NODE = re.compile(
    r'^\s*\[(\d+)\]\s+(\w+)\s+#([0-9a-fA-F]+)\s+\((-?\d+),(-?\d+)\s+(\d+)x(\d+)\)(.*)$'
)
RE_QUOTED = re.compile(r'"((?:[^"\\]|\\.)*)"')
RE_VAL_QUOTED = re.compile(r'val="((?:[^"\\]|\\.)*)"')
RE_IMG_DIMS = re.compile(r'(\d+)x(\d+)px\s+slot=(-?\d+)')
RE_CANVAS_CMDS = re.compile(r'cmds=(\d+)\s+logical=(\d+)x(\d+)')


def _unescape_quoted(s: str) -> str:
    return (
        s.replace(r"\"", '"')
        .replace(r"\\", "\\")
        .replace(r"\n", "\n")
        .replace(r"\t", "\t")
    )


def parse_inspect_tree(text: str) -> Dict[str, Any]:
    """
    Parses full `lexui-ctl inspect` output, isolating the webpage content
    subtree (nested inside the `Scroll` widget) from LexWeb's own chrome.
    """
    lines = text.splitlines()
    win_title = ""
    win_w = 0
    win_h = 0
    omnibox_val = ""
    scroll_depth: Optional[int] = None
    scroll_rect: Optional[Tuple[int, int, int, int]] = None

    total_nodes = 0
    content_nodes = 0
    content_boxes = 0
    text_nodes: List[str] = []
    interactive_nodes = 0
    image_nodes = 0
    decoded_images = 0
    canvas_nodes = 0
    canvas_cmds_total = 0

    for line in lines:
        mw = RE_WINDOW.match(line.strip())
        if mw:
            win_title = _unescape_quoted(mw.group(1))
            win_w = int(mw.group(2))
            win_h = int(mw.group(3))
            continue

        mn = RE_NODE.match(line)
        if not mn:
            continue
        depth = int(mn.group(1))
        kind = mn.group(2)
        x = int(mn.group(4))
        y = int(mn.group(5))
        w = int(mn.group(6))
        h = int(mn.group(7))
        rest = mn.group(8)
        total_nodes += 1

        if kind == "Input" and not omnibox_val:
            mv = RE_VAL_QUOTED.search(rest)
            if mv:
                omnibox_val = _unescape_quoted(mv.group(1))

        # Track webpage Scroll subtree
        if scroll_depth is not None and depth <= scroll_depth:
            scroll_depth = None

        if kind == "Scroll" and scroll_depth is None and scroll_rect is None:
            scroll_depth = depth
            scroll_rect = (x, y, w, h)
            continue

        if scroll_depth is not None and depth > scroll_depth:
            content_nodes += 1
            if "[INTERACTIVE]" in rest:
                interactive_nodes += 1
            if kind == "Box":
                content_boxes += 1
                # Interactive boxes sometimes hold inline label text directly
                mq = RE_QUOTED.search(rest)
                if mq:
                    t = _unescape_quoted(mq.group(1)).strip()
                    if t:
                        text_nodes.append(t)
            elif kind == "Text":
                mq = RE_QUOTED.search(rest)
                if mq:
                    t = _unescape_quoted(mq.group(1)).strip()
                    if t:
                        text_nodes.append(t)
            elif kind == "Image":
                image_nodes += 1
                mi = RE_IMG_DIMS.search(rest)
                if mi:
                    iw, ih, slot = int(mi.group(1)), int(mi.group(2)), int(mi.group(3))
                    if iw > 0 and ih > 0 and slot >= 0:
                        decoded_images += 1
            elif kind == "Canvas":
                canvas_nodes += 1
                mc = RE_CANVAS_CMDS.search(rest)
                if mc:
                    canvas_cmds_total += int(mc.group(1))

    # Raw HTML/CSS/JS leakage detector across all visible content Text nodes
    leaks: List[Dict[str, str]] = []
    for txt in text_nodes:
        for pat_name, pat in LEAK_PATTERNS:
            if pat.search(txt):
                leaks.append({"kind": pat_name, "snippet": txt[:140]})
                break

    full_text = " ".join(text_nodes)
    words = [w for w in re.split(r"\s+", full_text) if w]

    return {
        "window_title": win_title,
        "window_w": win_w,
        "window_h": win_h,
        "omnibox_url": omnibox_val,
        "scroll_rect": list(scroll_rect) if scroll_rect else None,
        "total_nodes": total_nodes,
        "content_nodes": content_nodes,
        "content_boxes": content_boxes,
        "text_node_count": len(text_nodes),
        "visible_text_chars": len(full_text),
        "visible_text_words": len(words),
        "visible_text_sample": full_text[:1000],
        "interactive_nodes": interactive_nodes,
        "image_nodes": image_nodes,
        "decoded_images": decoded_images,
        "canvas_nodes": canvas_nodes,
        "canvas_cmds_total": canvas_cmds_total,
        "leak_count": len(leaks),
        "leak_samples": leaks[:10],
    }


def compute_word_overlap(chromium_sample: str, lexweb_text: str) -> float:
    """Computes fraction of top significant Chromium words present in LexWeb's rendered text."""
    stop = {
        "the", "and", "for", "that", "with", "this", "from", "are", "was", "were",
        "have", "has", "had", "not", "but", "you", "your", "all", "can", "more",
        "about", "into", "their", "they", "will", "what", "when", "which", "who",
    }
    tok = lambda s: [w for w in re.findall(r"[a-z0-9]{3,}", s.lower()) if w not in stop]
    ch_words = list(dict.fromkeys(tok(chromium_sample)))[:80]
    if not ch_words:
        return 1.0
    lx_set = set(tok(lexweb_text))
    hits = sum(1 for w in ch_words if w in lx_set)
    return round(hits / len(ch_words), 4)


# ---------------------------------------------------------------------------
# 100% Offline Replay & Automated Visual/Structural Auditor
# ---------------------------------------------------------------------------

def resolve_lexweb_binaries() -> Tuple[Path, Path, Path]:
    host_cands = [
        LEXWEB_DIR / "out" / "lexui-host",
        REPO_ROOT / "lexui" / "out" / "lexui-host",
    ]
    shell_cands = [
        LEXWEB_DIR / "out" / "lexweb-shell",
    ]
    ctl_cands = [
        REPO_ROOT / "lexui" / "out" / "lexui-ctl",
        Path("/home/chris/Work/lexell/lexui/out/lexui-ctl"),
    ]
    host = next((p for p in host_cands if p.is_file()), None)
    shell = next((p for p in shell_cands if p.is_file()), None)
    ctl = next((p for p in ctl_cands if p.is_file()), None)
    if not host:
        raise FileNotFoundError(f"lexui-host not found in {host_cands}")
    if not shell:
        raise FileNotFoundError(f"lexweb-shell not found in {shell_cands}")
    if not ctl:
        raise FileNotFoundError(f"lexui-ctl not found in {ctl_cands}")
    return host, shell, ctl


def _run_lexweb_session(
    host_bin: Path,
    shell_bin: Path,
    ctl_bin: Path,
    warc_path: Path,
    target_url: Optional[str],
    out_png: Optional[Path],
    timeout_sec: float = 15.0,
) -> Dict[str, Any]:
    """
    Launches an isolated 100% offline lexui-host + lexweb-shell session,
    captures `lexui-ctl inspect`, and (if out_png is given) captures the real
    offscreen rendered pixels via SDL_VIDEODRIVER=offscreen -> PNG.
    """
    tmp = Path(tempfile.mkdtemp(prefix="lexweb_audit_"))
    ui_sock = tmp / "ui.sock"
    ctl_sock = tmp / "ctl.sock"
    cap_ppm = tmp / "cap.ppm"
    host_proc: Optional[subprocess.Popen[bytes]] = None
    shell_proc: Optional[subprocess.Popen[bytes]] = None

    try:
        env = os.environ.copy()
        use_offscreen_render = out_png is not None
        if use_offscreen_render:
            env["SDL_VIDEODRIVER"] = "offscreen"
            env["SDL_RENDER_DRIVER"] = "software"
            # Capture on frame 20 so slower multi-asset sites (Wikipedia/BBC) never
            # trigger capture prematurely while still parsing HTML/CSS/images.
            env["LEXTERM_CAPTURE_FRAME"] = "20"
            host_cmd = [
                str(host_bin),
                "--no-pty",
                "--exit-on-app-disconnect",
                "--socket",
                str(ui_sock),
                "--control-socket",
                str(ctl_sock),
                "--capture",
                str(cap_ppm),
            ]
        else:
            host_cmd = [
                str(host_bin),
                "--headless",
                "--no-pty",
                "--exit-on-app-disconnect",
                "--socket",
                str(ui_sock),
                "--control-socket",
                str(ctl_sock),
            ]

        host_proc = subprocess.Popen(
            host_cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            cwd=str(REPO_ROOT),
            env=env,
        )

        # Wait for sockets
        ready = False
        for _ in range(100):
            if ui_sock.exists() and ctl_sock.exists():
                ready = True
                break
            if host_proc.poll() is not None:
                break
            time.sleep(0.05)

        if not ready:
            h_err = b""
            try:
                _, h_err = host_proc.communicate(timeout=2)
            except Exception:
                pass
            return {"ok": False, "error": f"lexui-host failed to bind sockets: {h_err.decode('utf-8', 'replace')[:200]}"}

        shell_cmd = [
            str(shell_bin),
            "--offline",
            "--ephemeral",
            "--socket",
            str(ui_sock),
            "--warc",
            str(warc_path),
        ]
        if target_url:
            shell_cmd.extend(["--url", target_url])

        t0 = time.monotonic()
        shell_proc = subprocess.Popen(
            shell_cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            cwd=str(REPO_ROOT),
            env=env,
        )

        # Poll `lexui-ctl inspect` until LexWeb renders the document
        inspect_raw = ""
        parsed: Dict[str, Any] = {}
        deadline = time.monotonic() + timeout_sec
        rendered = False

        while time.monotonic() < deadline:
            if shell_proc.poll() is not None:
                break
            r = subprocess.run(
                [str(ctl_bin), "--socket", str(ctl_sock), "inspect"],
                capture_output=True,
                text=True,
                timeout=5.0,
            )
            if r.returncode == 0 and r.stdout:
                p = parse_inspect_tree(r.stdout)
                if p["window_title"] and p["window_title"] != "lexui-host" and p["content_nodes"] > 0:
                    inspect_raw = r.stdout
                    parsed = p
                    rendered = True
                    break
            time.sleep(0.15)

        render_ms = round((time.monotonic() - t0) * 1000.0, 1)

        # If offscreen screenshot capture is enabled, nudge harmless frames until cap_ppm is written
        png_written = False
        if use_offscreen_render and rendered:
            for _ in range(32):
                if cap_ppm.exists() and cap_ppm.stat().st_size > 100:
                    break
                try:
                    subprocess.run(
                        [str(ctl_bin), "--socket", str(ctl_sock), "key", "home"],
                        capture_output=True,
                        timeout=3.0,
                    )
                except Exception:
                    pass
                time.sleep(0.06)
            # Re-inspect once after final frame in case layout settled further
            try:
                r2 = subprocess.run(
                    [str(ctl_bin), "--socket", str(ctl_sock), "inspect"],
                    capture_output=True,
                    text=True,
                    timeout=5.0,
                )
                if r2.returncode == 0 and r2.stdout:
                    p2 = parse_inspect_tree(r2.stdout)
                    if p2["content_nodes"] >= parsed.get("content_nodes", 0):
                        inspect_raw = r2.stdout
                        parsed = p2
            except Exception:
                pass

        # Clean shutdown
        shell_rc = shell_proc.poll()
        if shell_rc is None:
            shell_proc.terminate()
            try:
                _, s_err = shell_proc.communicate(timeout=3)
            except Exception:
                shell_proc.kill()
                _, s_err = shell_proc.communicate(timeout=2)
        else:
            _, s_err = shell_proc.communicate(timeout=2)

        try:
            host_proc.wait(timeout=4)
        except Exception:
            host_proc.terminate()
            try:
                host_proc.wait(timeout=2)
            except Exception:
                host_proc.kill()

        if use_offscreen_render and out_png is not None and cap_ppm.exists() and cap_ppm.stat().st_size > 100:
            w, h, rgb = read_ppm_p6(cap_ppm)
            write_png_rgb(out_png, w, h, rgb)
            png_written = True

        if not rendered:
            return {
                "ok": False,
                "error": f"LexWeb did not render content within {timeout_sec}s (rc={shell_rc}, stderr={s_err.decode('utf-8', 'replace')[:200]})",
                "render_ms": render_ms,
            }

        return {
            "ok": True,
            "render_ms": render_ms,
            "inspect": parsed,
            "inspect_lines": len(inspect_raw.splitlines()),
            "png_written": png_written,
            "png_path": str(out_png) if (png_written and out_png) else None,
        }
    finally:
        for p in (shell_proc, host_proc):
            if p is not None and p.poll() is None:
                try:
                    p.kill()
                    p.wait(timeout=1)
                except Exception:
                    pass
        shutil.rmtree(tmp, ignore_errors=True)


def audit_site(
    slug: str,
    out_dir: Path,
    host_bin: Path,
    shell_bin: Path,
    ctl_bin: Path,
    timeout_sec: float = 15.0,
) -> Dict[str, Any]:
    warc_path = out_dir / f"{slug}.warc"
    ch_json_path = out_dir / f"{slug}.chromium.json"
    ch_png_path = out_dir / f"{slug}.chromium.png"
    lx_png_path = out_dir / f"{slug}.lexweb.png"

    ch_meta = json.loads(ch_json_path.read_text(encoding="utf-8"))
    print(f"[audit] {slug} ({ch_meta.get('primary_url', '')}) ...", flush=True)

    # 1. Primary page offline replay + screenshot + inspect
    sess = _run_lexweb_session(
        host_bin, shell_bin, ctl_bin, warc_path, target_url=None, out_png=lx_png_path, timeout_sec=timeout_sec
    )
    if not sess.get("ok"):
        return {
            "slug": slug,
            "url": ch_meta.get("primary_url", ""),
            "status": "FAIL",
            "issues": [sess.get("error", "replay failed")],
            "primary": sess,
        }

    ins = sess["inspect"]
    ch_words = max(1, int(ch_meta.get("visible_text_words", 0)))
    lx_words = int(ins.get("visible_text_words", 0))
    word_ratio = round(min(1.0, lx_words / ch_words), 4)
    word_overlap = compute_word_overlap(
        ch_meta.get("visible_text_sample", ""),
        ins.get("visible_text_sample", ""),
    )

    # 2. Visual comparison (crop out LexWeb chrome using exact Scroll rect!)
    vis_diff: Dict[str, Any] = {}
    lx_vis: Dict[str, Any] = {}
    ch_vis = ch_meta.get("visual_metrics")
    if ch_png_path.is_file() and not ch_vis:
        cw, ch_h, crgb = read_png_rgb(ch_png_path)
        ch_vis = compute_image_metrics(cw, ch_h, crgb)

    if sess.get("png_written") and lx_png_path.is_file():
        lw, lh, lrgb = read_png_rgb(lx_png_path)
        crop = None
        srect = ins.get("scroll_rect")
        if srect and len(srect) == 4:
            sx, sy, sw, sh = srect
            # Scale scroll rect if window logical size differs from capture size
            win_w = ins.get("window_w") or lw
            win_h = ins.get("window_h") or lh
            if win_w > 0 and win_h > 0:
                crop = (
                    int(sx * lw / win_w),
                    int(sy * lh / win_h),
                    int(sw * lw / win_w),
                    int(sh * lh / win_h),
                )
        lx_vis = compute_image_metrics(lw, lh, lrgb, crop=crop)
        if ch_vis:
            vis_diff = compare_visual_metrics(lx_vis, ch_vis)

    # 3. Verify offline navigation to a captured linked page inside the WARC
    linked_check: Dict[str, Any] = {"tested": False}
    linked_pages = ch_meta.get("linked_pages", [])
    if linked_pages:
        lp = linked_pages[0]
        lurl = lp["url"]
        lsess = _run_lexweb_session(
            host_bin, shell_bin, ctl_bin, warc_path, target_url=lurl, out_png=None, timeout_sec=timeout_sec
        )
        if lsess.get("ok"):
            lins = lsess["inspect"]
            nav_ok = (
                lins.get("content_boxes", 0) > 0
                and lins.get("visible_text_words", 0) > 0
                and "archive not found" not in lins.get("visible_text_sample", "").lower()
                and "offline" not in lins.get("window_title", "").lower()
            )
            linked_check = {
                "tested": True,
                "ok": nav_ok,
                "url": lurl,
                "chromium_title": lp.get("title", ""),
                "lexweb_title": lins.get("window_title", ""),
                "omnibox_url": lins.get("omnibox_url", ""),
                "content_boxes": lins.get("content_boxes", 0),
                "visible_text_words": lins.get("visible_text_words", 0),
                "leak_count": lins.get("leak_count", 0),
                "render_ms": lsess.get("render_ms", 0.0),
            }
        else:
            linked_check = {
                "tested": True,
                "ok": False,
                "url": lurl,
                "error": lsess.get("error", "linked replay failed"),
            }

    # 4. Automated issue detection & status classification
    issues: List[str] = []
    warns: List[str] = []

    if (ins["content_boxes"] + ins["canvas_nodes"]) < 2 or ins["visible_text_words"] == 0:
        issues.append("blank/empty content tree")
    if ins["leak_count"] > 0:
        sample = ins["leak_samples"][0]
        issues.append(f"raw HTML/CSS leak x{ins['leak_count']} ({sample['kind']}: {sample['snippet'][:60]!r})")
    if lx_vis and lx_vis.get("luma_std", 0.0) < 2.0 and lx_vis.get("non_dominant_fraction", 0.0) < 0.005:
        issues.append("blank/solid-color framebuffer")
    if linked_check.get("tested") and not linked_check.get("ok"):
        issues.append(f"offline linked-page nav failed ({linked_check.get('url', '')})")
    if linked_check.get("leak_count", 0) > 0:
        warns.append(f"linked-page HTML/CSS leak x{linked_check['leak_count']}")

    ch_imgs = int(ch_meta.get("visible_img_count", 0))
    if ch_imgs > 0 and ins["decoded_images"] == 0:
        warns.append(f"0/{ch_imgs} images decoded")
    if word_overlap < 0.25 and ch_words > 20:
        warns.append(f"low text overlap ({word_overlap*100:.0f}%)")
    if vis_diff and vis_diff.get("visual_similarity", 1.0) < 0.45:
        warns.append(f"low visual similarity ({vis_diff['visual_similarity']:.2f})")

    status = "FAIL" if issues else ("WARN" if warns else "PASS")

    return {
        "slug": slug,
        "url": ch_meta.get("primary_url", ""),
        "status": status,
        "issues": issues,
        "warnings": warns,
        "render_ms": sess["render_ms"],
        "warc_kib": round(warc_path.stat().st_size / 1024.0, 1),
        "chromium": {
            "title": ch_meta.get("title", ""),
            "words": ch_words,
            "visible_imgs": ch_imgs,
            "in_viewport_imgs": int(ch_meta.get("in_viewport_img_count", 0)),
            "visible_links": int(ch_meta.get("visible_link_count", 0)),
            "svgs": int(ch_meta.get("svg_count", 0)),
            "non_white_pct": round(float(ch_meta.get("non_white_fraction", 0.0)) * 100.0, 1),
        },
        "lexweb": {
            "title": ins["window_title"],
            "omnibox_url": ins["omnibox_url"],
            "content_boxes": ins["content_boxes"],
            "text_nodes": ins["text_node_count"],
            "words": lx_words,
            "word_ratio": word_ratio,
            "word_overlap": word_overlap,
            "leak_count": ins["leak_count"],
            "leak_samples": ins["leak_samples"],
            "decoded_images": ins["decoded_images"],
            "image_nodes": ins["image_nodes"],
            "interactive_links": ins["interactive_nodes"],
            "svg_canvases": ins["canvas_nodes"],
            "non_white_pct": round(lx_vis.get("non_white_fraction", 0.0) * 100.0, 1) if lx_vis else None,
            "non_dominant_pct": round(lx_vis.get("non_dominant_fraction", 0.0) * 100.0, 1) if lx_vis else None,
            "luma_std": lx_vis.get("luma_std") if lx_vis else None,
            "png_path": sess.get("png_path"),
        },
        "visual_diff": vis_diff,
        "linked_nav": linked_check,
    }


def render_audit_markdown(results: List[Dict[str, Any]]) -> str:
    lines = [
        "### LexWeb Real-Site Offline WARC Audit Report (vs Headless Chromium)",
        "",
        "| Site | Status | Boxes | Text Overlap | Leaks | Imgs (LX/CH) | Links (LX/CH) | SVGs (LX/CH) | Non-White (LX/CH) | Vis Sim | Linked Nav |",
        "| --- | :---: | ---: | ---: | ---: | :---: | :---: | :---: | :---: | ---: | :---: |",
    ]
    for r in results:
        slug = r["slug"]
        st = r["status"]
        if "lexweb" not in r:
            lines.append(f"| `{slug}` | **{st}** | - | - | - | - | - | - | - | - | FAIL |")
            continue
        lx = r["lexweb"]
        ch = r["chromium"]
        vd = r.get("visual_diff", {})
        ln = r.get("linked_nav", {})
        nw_lx = f"{lx['non_white_pct']:.1f}%" if lx.get("non_white_pct") is not None else "n/a"
        nw_ch = f"{ch['non_white_pct']:.1f}%"
        vsim = f"{vd['visual_similarity']:.2f}" if "visual_similarity" in vd else "n/a"
        if not ln.get("tested"):
            ln_str = "n/a"
        elif ln.get("ok"):
            ln_str = f"PASS ({ln.get('visible_text_words', 0)}w)"
        else:
            ln_str = "FAIL"
        lines.append(
            f"| `{slug}` | **{st}** | {lx['content_boxes']} | {lx['word_overlap']*100:.0f}% | "
            f"{lx['leak_count']} | {lx['decoded_images']}/{ch['visible_imgs']} | "
            f"{lx['interactive_links']}/{ch['visible_links']} | {lx['svg_canvases']}/{ch['svgs']} | "
            f"{nw_lx}/{nw_ch} | {vsim} | {ln_str} |"
        )

    notes: List[str] = []
    for r in results:
        msgs = list(r.get("issues", [])) + [f"warn: {w}" for w in r.get("warnings", [])]
        if msgs:
            notes.append(f"- **`{r['slug']}`**: " + "; ".join(msgs))
    if notes:
        lines.append("")
        lines.append("#### Diagnostics")
        lines.extend(notes)
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# CLI Entrypoint
# ---------------------------------------------------------------------------

def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="Real-Site Offline WARC Snapshot & Chromium Visual/Structural Diff Harness for LexWeb"
    )
    parser.add_argument("--record", action="store_true", help="Record real-site WARC + Chromium ground truth via CDP")
    parser.add_argument("--audit", action="store_true", help="Run 100%% offline LexWeb replay & visual/structural audit")
    parser.add_argument("--site", action="append", default=[], help="Filter to specific site slug (repeatable or comma-separated)")
    parser.add_argument("--links", type=int, default=1, help="Same-origin linked pages to capture per site (default: 1)")
    parser.add_argument("--max-asset-bytes", type=int, default=DEFAULT_MAX_ASSET_BYTES, help="Max single asset size in bytes (default: 2 MiB)")
    parser.add_argument("--chromium", default=None, help="Path to Chromium binary (default: /usr/bin/chromium)")
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR, help="Output directory for real snapshots")
    parser.add_argument("--timeout", type=float, default=15.0, help="Per-site audit timeout in seconds")
    args = parser.parse_args(argv)

    if not args.record and not args.audit:
        parser.print_help()
        return 2

    wanted_slugs: Set[str] = set()
    for s in args.site:
        for part in s.split(","):
            if part.strip():
                wanted_slugs.add(part.strip())

    out_dir: Path = args.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)

    if args.record:
        chromium_bin = find_chromium_binary(args.chromium)
        sites = [s for s in DEFAULT_SITES if not wanted_slugs or s["slug"] in wanted_slugs]
        if not sites:
            print(f"No matching sites for {sorted(wanted_slugs)}", file=sys.stderr)
            return 1
        recorded = []
        for scfg in sites:
            try:
                meta = record_site(
                    scfg,
                    out_dir=out_dir,
                    chromium_bin=chromium_bin,
                    num_links=args.links,
                    max_asset_bytes=args.max_asset_bytes,
                )
                recorded.append(meta)
            except Exception as exc:
                print(f"[record] ERROR on {scfg['slug']}: {exc}", file=sys.stderr)
                return 1
        print(f"\n[record] Completed {len(recorded)} site snapshot(s) in {out_dir}")

    if args.audit:
        host_bin, shell_bin, ctl_bin = resolve_lexweb_binaries()
        # Discover recorded snapshots in curated order first, then any extra slugs
        curated_order = [s["slug"] for s in DEFAULT_SITES]
        found_slugs = [
            p.stem.replace(".chromium", "")
            for p in sorted(out_dir.glob("*.chromium.json"))
            if (out_dir / (p.stem.replace(".chromium", "") + ".warc")).is_file()
        ]
        ordered_slugs = [s for s in curated_order if s in found_slugs] + [
            s for s in found_slugs if s not in curated_order
        ]
        if wanted_slugs:
            ordered_slugs = [s for s in ordered_slugs if s in wanted_slugs]
        if not ordered_slugs:
            print(f"No recorded snapshots found in {out_dir}. Run --record first.", file=sys.stderr)
            return 1

        results: List[Dict[str, Any]] = []
        for slug in ordered_slugs:
            res = audit_site(slug, out_dir, host_bin, shell_bin, ctl_bin, timeout_sec=args.timeout)
            results.append(res)

        report_md = render_audit_markdown(results)
        print("\n" + report_md + "\n")

        report_obj = {
            "generated_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "out_dir": str(out_dir),
            "summary": {
                "total": len(results),
                "pass": sum(1 for r in results if r["status"] == "PASS"),
                "warn": sum(1 for r in results if r["status"] == "WARN"),
                "fail": sum(1 for r in results if r["status"] == "FAIL"),
            },
            "results": results,
        }
        report_path = out_dir / "audit_report.json"
        report_path.write_text(json.dumps(report_obj, indent=2), encoding="utf-8")
        print(f"[audit] Saved detailed report to {report_path}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
