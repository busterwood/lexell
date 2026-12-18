#!/usr/bin/env python3
"""
lexweb-corpus WARC 1.1 recorder & deterministic offline archive generator.

Modes:
  --generate-offline [--site SLUG] [--use-chromium-boxes]
      Deterministically generates ISO 28500 WARC/1.1 archives under warc/<slug>.warc
      and 1280x800 reference bounding boxes under ref/<slug>.boxes.json for all 50
      sites in sites_top50.json using pure Python 3 stdlib (with optional brotli/PIL).

  --record [--site SLUG] [--chromium PATH]
      Uses headless Chromium (--headless --disable-gpu --window-size=1280,800) to
      capture live HTML + real getBoundingClientRect() reference bounding boxes into
      WARC/1.1 + ref/<slug>.boxes.json.
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import http.client
import json
import math
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
import zlib
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

CORPUS_DIR = Path(__file__).resolve().parent
MANIFEST_PATH = CORPUS_DIR / "sites_top50.json"
WARC_DIR = CORPUS_DIR / "warc"
REF_DIR = CORPUS_DIR / "ref"
WARC_DATE = "2026-01-15T00:00:00Z"
VIEWPORT_W = 1280
VIEWPORT_H = 800

TRACKER_URLS = [
    "https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js",
    "https://www.google-analytics.com/analytics.js",
    "https://securepubads.g.doubleclick.net/tag/js/gpt.js",
]
TRACKER_PIXEL_URL = "https://www.google-analytics.com/collect?v=1&tid=UA-000000-1"

SHARED_IMMUTABLE_RUNTIME_URL = (
    "https://cdn.lexweb-static.test/vendor/runtime-v4.2.0.immutable.js"
)
SHARED_IMMUTABLE_UIKIT_URL = (
    "https://cdn.lexweb-static.test/vendor/ui-kit-v2.1.0.immutable.js"
)

# ---------------------------------------------------------------------------
# Deterministic compression helpers (gzip + Brotli with pure-Python fallback)
# ---------------------------------------------------------------------------


def compress_gzip(data: bytes) -> bytes:
    return gzip.compress(data, compresslevel=6, mtime=0)


def _brotli_uncompressed_metablock(data: bytes) -> bytes:
    """Pure-Python RFC 7932 valid Brotli stream using uncompressed meta-blocks."""
    # Emit a minimal valid RFC 7932 stream: WBITS=16 (single 0 bit),
    # then chunks up to 65536 bytes as uncompressed meta-blocks, then ISLASTEMPTY.
    bits = 0
    nbits = 0
    out = bytearray()

    def put_bits(val: int, count: int) -> None:
        nonlocal bits, nbits
        bits |= (val & ((1 << count) - 1)) << nbits
        nbits += count
        while nbits >= 8:
            out.append(bits & 0xFF)
            bits >>= 8
            nbits -= 8

    def align_byte() -> None:
        nonlocal bits, nbits
        if nbits > 0:
            out.append(bits & 0xFF)
            bits = 0
            nbits = 0

    put_bits(0, 1)  # WBITS = 16
    offset = 0
    total = len(data)
    while offset < total:
        chunk = data[offset : offset + 65536]
        offset += len(chunk)
        put_bits(0, 1)  # ISLAST = 0
        put_bits(0, 2)  # MNIBBLES = 4 nibbles (16-bit MLEN - 1)
        put_bits(len(chunk) - 1, 16)
        put_bits(1, 1)  # ISUNCOMPRESSED = 1
        align_byte()
        out.extend(chunk)
    put_bits(1, 1)  # ISLAST = 1
    put_bits(1, 1)  # ISLASTEMPTY = 1
    align_byte()
    return bytes(out)


def compress_brotli(data: bytes) -> bytes:
    """Compress bytes using Brotli (python brotli -> brotli CLI -> pure-Python RFC 7932)."""
    try:
        import brotli  # type: ignore

        return brotli.compress(data, quality=6)
    except Exception:
        pass

    brotli_bin = shutil.which("brotli")
    if brotli_bin:
        try:
            proc = subprocess.run(
                [brotli_bin, "-q", "6", "-c"],
                input=data,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                check=True,
                timeout=10,
            )
            if proc.stdout:
                return proc.stdout
        except Exception:
            pass

    return _brotli_uncompressed_metablock(data)


# ---------------------------------------------------------------------------
# Pure-Python valid PNG encoder (RGB 64x48)
# ---------------------------------------------------------------------------


def _png_chunk(tag: bytes, payload: bytes) -> bytes:
    crc = zlib.crc32(tag + payload) & 0xFFFFFFFF
    return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)


def make_png(width: int = 64, height: int = 48, seed: int = 1) -> bytes:
    r0 = (seed * 53 + 40) % 200
    g0 = (seed * 97 + 60) % 200
    b0 = (seed * 131 + 80) % 200
    rows = bytearray()
    for y in range(height):
        rows.append(0)  # Filter type 0 (None)
        for x in range(width):
            stripe = 32 if ((x + y + seed * 3) // 8) % 2 == 0 else 0
            r = (r0 + (x * 55) // max(1, width - 1) + stripe) & 0xFF
            g = (g0 + (y * 55) // max(1, height - 1)) & 0xFF
            b = (b0 + ((x ^ y) & 0x1F)) & 0xFF
            rows.extend((r, g, b))
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    idat = zlib.compress(bytes(rows), level=6)
    return (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", idat)
        + _png_chunk(b"IEND", b"")
    )


# ---------------------------------------------------------------------------
# Pure-Python valid Baseline DCT JPEG encoder (128x96 RGB YCbCr 4:4:4 SOF0)
# ---------------------------------------------------------------------------

# Standard JPEG Annex K quantization tables (natural -> zigzag order)
_ZIGZAG = [
    0, 1, 8, 16, 9, 2, 3, 10,
    17, 24, 32, 25, 18, 11, 4, 5,
    12, 19, 26, 33, 40, 48, 41, 34,
    27, 20, 13, 6, 7, 14, 21, 28,
    35, 42, 49, 56, 57, 50, 43, 36,
    29, 22, 15, 23, 30, 37, 44, 51,
    58, 59, 52, 45, 38, 31, 39, 46,
    53, 60, 61, 54, 47, 55, 62, 63,
]

_LUMA_Q = [
    8, 6, 6, 7, 6, 5, 8, 7,
    7, 7, 9, 9, 8, 10, 12, 20,
    13, 12, 11, 11, 12, 25, 18, 19,
    15, 20, 29, 26, 31, 30, 29, 26,
    28, 28, 32, 36, 46, 39, 32, 34,
    44, 35, 28, 28, 40, 55, 41, 44,
    48, 49, 52, 52, 52, 31, 39, 57,
    61, 56, 50, 60, 46, 51, 52, 50,
]

_CHROMA_Q = [
    9, 9, 9, 12, 11, 12, 24, 13,
    13, 24, 50, 33, 28, 33, 50, 50,
    50, 50, 50, 50, 50, 50, 50, 50,
    50, 50, 50, 50, 50, 50, 50, 50,
    50, 50, 50, 50, 50, 50, 50, 50,
    50, 50, 50, 50, 50, 50, 50, 50,
    50, 50, 50, 50, 50, 50, 50, 50,
    50, 50, 50, 50, 50, 50, 50, 50,
]

# Standard Annex K Huffman tables
_STD_DC_LUMA_BITS = [0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0]
_STD_DC_LUMA_VALS = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]

_STD_DC_CHROMA_BITS = [0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0]
_STD_DC_CHROMA_VALS = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]

_STD_AC_LUMA_BITS = [0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 125]
_STD_AC_LUMA_VALS = [
    0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12,
    0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07,
    0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xA1, 0x08,
    0x23, 0x42, 0xB1, 0xC1, 0x15, 0x52, 0xD1, 0xF0,
    0x24, 0x33, 0x62, 0x72, 0x82, 0x09, 0x0A, 0x16,
    0x17, 0x18, 0x19, 0x1A, 0x25, 0x26, 0x27, 0x28,
    0x29, 0x2A, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39,
    0x3A, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49,
    0x4A, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59,
    0x5A, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69,
    0x6A, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79,
    0x7A, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89,
    0x8A, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98,
    0x99, 0x9A, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7,
    0xA8, 0xA9, 0xAA, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6,
    0xB7, 0xB8, 0xB9, 0xBA, 0xC2, 0xC3, 0xC4, 0xC5,
    0xC6, 0xC7, 0xC8, 0xC9, 0xCA, 0xD2, 0xD3, 0xD4,
    0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0xDA, 0xE1, 0xE2,
    0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA,
    0xF1, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8,
    0xF9, 0xFA,
]

_STD_AC_CHROMA_BITS = [0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 119]
_STD_AC_CHROMA_VALS = [
    0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21,
    0x31, 0x06, 0x12, 0x41, 0x51, 0x07, 0x61, 0x71,
    0x13, 0x22, 0x32, 0x81, 0x08, 0x14, 0x42, 0x91,
    0xA1, 0xB1, 0xC1, 0x09, 0x23, 0x33, 0x52, 0xF0,
    0x15, 0x62, 0x72, 0xD1, 0x0A, 0x16, 0x24, 0x34,
    0xE1, 0x25, 0xF1, 0x17, 0x18, 0x19, 0x1A, 0x26,
    0x27, 0x28, 0x29, 0x2A, 0x35, 0x36, 0x37, 0x38,
    0x39, 0x3A, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48,
    0x49, 0x4A, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58,
    0x59, 0x5A, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68,
    0x69, 0x6A, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78,
    0x79, 0x7A, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87,
    0x88, 0x89, 0x8A, 0x92, 0x93, 0x94, 0x95, 0x96,
    0x97, 0x98, 0x99, 0x9A, 0xA2, 0xA3, 0xA4, 0xA5,
    0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xB2, 0xB3, 0xB4,
    0xB5, 0xB6, 0xB7, 0xB8, 0xB9, 0xBA, 0xC2, 0xC3,
    0xC4, 0xC5, 0xC6, 0xC7, 0xC8, 0xC9, 0xCA, 0xD2,
    0xD3, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0xDA,
    0xE2, 0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9,
    0xEA, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8,
    0xF9, 0xFA,
]


def _build_huff_table(bits: List[int], vals: List[int]) -> Dict[int, Tuple[int, int]]:
    table: Dict[int, Tuple[int, int]] = {}
    code = 0
    idx = 0
    for length in range(1, 17):
        for _ in range(bits[length - 1]):
            table[vals[idx]] = (code, length)
            code += 1
            idx += 1
        code <<= 1
    return table


_H_DC_LUMA = _build_huff_table(_STD_DC_LUMA_BITS, _STD_DC_LUMA_VALS)
_H_DC_CHROMA = _build_huff_table(_STD_DC_CHROMA_BITS, _STD_DC_CHROMA_VALS)
_H_AC_LUMA = _build_huff_table(_STD_AC_LUMA_BITS, _STD_AC_LUMA_VALS)
_H_AC_CHROMA = _build_huff_table(_STD_AC_CHROMA_BITS, _STD_AC_CHROMA_VALS)


class _JpegBitWriter:
    def __init__(self) -> None:
        self.buf = bytearray()
        self.acc = 0
        self.nbits = 0

    def write(self, val: int, count: int) -> None:
        self.acc = (self.acc << count) | (val & ((1 << count) - 1))
        self.nbits += count
        while self.nbits >= 8:
            self.nbits -= 8
            b = (self.acc >> self.nbits) & 0xFF
            self.buf.append(b)
            if b == 0xFF:
                self.buf.append(0x00)

    def flush(self) -> bytes:
        if self.nbits > 0:
            pad = 8 - self.nbits
            self.write((1 << pad) - 1, pad)
        return bytes(self.buf)


def _jpeg_vli(val: int) -> Tuple[int, int]:
    if val == 0:
        return (0, 0)
    aval = abs(val)
    cat = aval.bit_length()
    bits = val if val > 0 else ((1 << cat) - 1 + val)
    return (cat, bits)


def _encode_block(
    bw: _JpegBitWriter,
    dc: int,
    prev_dc: int,
    ac_coeffs: List[Tuple[int, int]],
    dc_tbl: Dict[int, Tuple[int, int]],
    ac_tbl: Dict[int, Tuple[int, int]],
) -> int:
    diff = dc - prev_dc
    cat, bits = _jpeg_vli(diff)
    hcode, hlen = dc_tbl[cat]
    bw.write(hcode, hlen)
    if cat:
        bw.write(bits, cat)

    last_idx = 0
    for zz_idx, coeff in ac_coeffs:
        if coeff == 0:
            continue
        run = zz_idx - last_idx - 1
        while run >= 16:
            zcode, zlen = ac_tbl[0xF0]
            bw.write(zcode, zlen)
            run -= 16
        acat, abits = _jpeg_vli(coeff)
        sym = (run << 4) | acat
        acode, alen = ac_tbl[sym]
        bw.write(acode, alen)
        bw.write(abits, acat)
        last_idx = zz_idx

    if last_idx < 63:
        eob_code, eob_len = ac_tbl[0x00]
        bw.write(eob_code, eob_len)
    return dc


def make_jpeg(width: int = 128, height: int = 96, seed: int = 1) -> bytes:
    """Generate a valid baseline DCT JPEG (SOF0, 128x96, YCbCr 4:4:4) with DC+AC content."""
    assert width % 8 == 0 and height % 8 == 0
    out = bytearray()
    out.extend(b"\xFF\xD8")  # SOI

    # APP0 JFIF
    app0 = b"JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00"
    out.extend(b"\xFF\xE0" + struct.pack(">H", len(app0) + 2) + app0)

    # DQT (table 0 = luma, table 1 = chroma)
    luma_zz = bytes(_LUMA_Q[i] for i in _ZIGZAG)
    chroma_zz = bytes(_CHROMA_Q[i] for i in _ZIGZAG)
    out.extend(b"\xFF\xDB" + struct.pack(">H", 2 + 1 + 64) + b"\x00" + luma_zz)
    out.extend(b"\xFF\xDB" + struct.pack(">H", 2 + 1 + 64) + b"\x01" + chroma_zz)

    # SOF0 (8-bit precision, height, width, 3 components, 1x1 sampling)
    sof0 = struct.pack(
        ">BHHB" + "BBB" * 3,
        8, height, width, 3,
        1, 0x11, 0,
        2, 0x11, 1,
        3, 0x11, 1,
    )
    out.extend(b"\xFF\xC0" + struct.pack(">H", len(sof0) + 2) + sof0)

    # DHT tables
    for tc_th, bits, vals in [
        (0x00, _STD_DC_LUMA_BITS, _STD_DC_LUMA_VALS),
        (0x01, _STD_DC_CHROMA_BITS, _STD_DC_CHROMA_VALS),
        (0x10, _STD_AC_LUMA_BITS, _STD_AC_LUMA_VALS),
        (0x11, _STD_AC_CHROMA_BITS, _STD_AC_CHROMA_VALS),
    ]:
        payload = bytes([tc_th]) + bytes(bits) + bytes(vals)
        out.extend(b"\xFF\xC4" + struct.pack(">H", len(payload) + 2) + payload)

    # SOS
    sos = bytes([3, 1, 0x00, 2, 0x11, 3, 0x11, 0, 63, 0])
    out.extend(b"\xFF\xDA" + struct.pack(">H", len(sos) + 2) + sos)

    # Entropy-coded MCUs: smooth spatial gradient + subtle AC frequency texture
    bw = _JpegBitWriter()
    prev_y = prev_cb = prev_cr = 0
    bx_cnt = width // 8
    by_cnt = height // 8
    cb_base = ((seed * 29) % 40) - 20
    cr_base = ((seed * 47) % 40) - 20

    for by in range(by_cnt):
        for bx in range(bx_cnt):
            # Quantized DC values in safe [-45, 45] range
            dc_y = int(-30 + (bx * 45) // max(1, bx_cnt - 1) + (by * 20) // max(1, by_cnt - 1))
            dc_cb = cb_base + (bx - bx_cnt // 2)
            dc_cr = cr_base + (by - by_cnt // 2)
            # Non-zero low-frequency AC terms in zigzag order (indices 1, 2, 5)
            ac_y = [(1, -3 if (bx + by) % 2 == 0 else 3), (2, 2), (5, 1 if (bx + seed) % 3 == 0 else -1)]
            ac_c = [(1, 1 if bx % 2 == 0 else -1)]
            prev_y = _encode_block(bw, dc_y, prev_y, ac_y, _H_DC_LUMA, _H_AC_LUMA)
            prev_cb = _encode_block(bw, dc_cb, prev_cb, ac_c, _H_DC_CHROMA, _H_AC_CHROMA)
            prev_cr = _encode_block(bw, dc_cr, prev_cr, ac_c, _H_DC_CHROMA, _H_AC_CHROMA)

    out.extend(bw.flush())
    out.extend(b"\xFF\xD9")  # EOI
    return bytes(out)


# ---------------------------------------------------------------------------
# Pure-Python valid WebP VP8L Lossless encoder (64x48)
# ---------------------------------------------------------------------------


class _LsbBitWriter:
    def __init__(self) -> None:
        self.buf = bytearray()
        self.acc = 0
        self.nbits = 0

    def write(self, val: int, count: int) -> None:
        self.acc |= (val & ((1 << count) - 1)) << self.nbits
        self.nbits += count
        while self.nbits >= 8:
            self.buf.append(self.acc & 0xFF)
            self.acc >>= 8
            self.nbits -= 8

    def finish(self) -> bytes:
        if self.nbits > 0:
            self.buf.append(self.acc & 0xFF)
            self.acc = 0
            self.nbits = 0
        return bytes(self.buf)


def make_webp_vp8l(width: int = 64, height: int = 48, seed: int = 1) -> bytes:
    """Generate a valid WebP VP8L lossless image (RIFF/WEBP + VP8L chunk)."""
    bw = _LsbBitWriter()
    # VP8L signature 0x2f
    bw.write(0x2F, 8)
    # 14-bit (width-1), 14-bit (height-1), 1-bit alpha_is_used, 3-bit version=0
    bw.write(width - 1, 14)
    bw.write(height - 1, 14)
    bw.write(0, 1)  # alpha_is_used = 0 (opaque)
    bw.write(0, 3)  # version = 0

    bw.write(0, 1)  # transform_present = 0
    bw.write(0, 1)  # color_cache_used = 0
    bw.write(0, 1)  # meta_prefix_codes = 0

    # Two distinct colors deterministically derived from seed
    g0, g1 = (seed * 37 + 48) & 0xFF, (seed * 37 + 168) & 0xFF
    r0, r1 = (seed * 61 + 32) & 0xFF, (seed * 61 + 192) & 0xFF
    b0, b1 = (seed * 89 + 64) & 0xFF, (seed * 89 + 216) & 0xFF

    # 1) Green/length/cache prefix code: simple 2-symbol code
    bw.write(1, 1)  # simple_code_length_code = 1
    bw.write(1, 1)  # num_symbols - 1 = 1 (2 symbols)
    bw.write(1, 1)  # is_first_8bits = 1
    bw.write(g0, 8)
    bw.write(g1, 8)

    # 2) Red prefix code: simple 2-symbol code
    bw.write(1, 1)
    bw.write(1, 1)
    bw.write(1, 1)
    bw.write(r0, 8)
    bw.write(r1, 8)

    # 3) Blue prefix code: simple 2-symbol code
    bw.write(1, 1)
    bw.write(1, 1)
    bw.write(1, 1)
    bw.write(b0, 8)
    bw.write(b1, 8)

    # 4) Alpha prefix code: simple 1-symbol code (255 -> 0 bits/pixel)
    bw.write(1, 1)
    bw.write(0, 1)  # 1 symbol
    bw.write(1, 1)  # is_first_8bits = 1
    bw.write(255, 8)

    # 5) Distance prefix code: simple 1-symbol code (0 -> 0 bits/pixel)
    bw.write(1, 1)
    bw.write(0, 1)
    bw.write(0, 1)  # 1-bit symbol
    bw.write(0, 1)

    # Pixel data in VP8L order: Green, Red, Blue (Alpha is 0-bit constant 255)
    for y in range(height):
        for x in range(width):
            checker = ((x // 8) + (y // 8)) & 1
            stripe = ((x + seed) // 16) & 1
            bw.write(checker, 1)  # G
            bw.write(stripe, 1)   # R
            bw.write(checker ^ stripe, 1)  # B

    vp8l = bw.finish()
    pad = b"\x00" if (len(vp8l) % 2 == 1) else b""
    riff_payload = b"WEBP" + b"VP8L" + struct.pack("<I", len(vp8l)) + vp8l + pad
    return b"RIFF" + struct.pack("<I", len(riff_payload)) + riff_payload


# ---------------------------------------------------------------------------
# Pure-Python valid minimal SFNT TTF wrapped into WOFF 1.0
# ---------------------------------------------------------------------------


def _sfnt_checksum(data: bytes) -> int:
    padded = data + b"\x00" * ((4 - (len(data) % 4)) % 4)
    total = 0
    for i in range(0, len(padded), 4):
        total = (total + struct.unpack(">I", padded[i : i + 4])[0]) & 0xFFFFFFFF
    return total


def make_woff1(family: str = "LexWebSans") -> bytes:
    """Build a compact, valid TrueType SFNT font and package it as WOFF 1.0."""
    # Simple 2-glyph font: glyph 0 = .notdef (empty), glyph 1 = rectangular box (ASCII 0x20..0x7E)
    upem = 1000
    # glyf: glyph 0 empty, glyph 1 simple 4-point contour box (50,0)-(550,700)
    # numberOfContours=1, xMin=50, yMin=0, xMax=550, yMax=700
    # endPtsOfContours=[3], instructionLength=0
    # flags: 4 points, all on-curve (0x01), short positive/negative deltas
    # pts: (50,0) -> (550,0) [dx=+500, dy=0] -> (550,700) [dx=0, dy=+700] -> (50,700) [dx=-500, dy=0]
    # Use 2-byte signed deltas for simplicity (flags = 0x01 for all 4 points):
    glyph1 = struct.pack(
        ">hhhhhHH4B4h4h",
        1, 50, 0, 550, 700,
        3, 0,
        0x01, 0x01, 0x01, 0x01,
        50, 500, 0, -500,
        0, 0, 700, 0,
    )
    if len(glyph1) % 4:
        glyph1 += b"\x00" * (4 - (len(glyph1) % 4))
    glyf = glyph1  # glyph 0 has length 0 at offset 0; glyph 1 at offset 0..len(glyph1)
    loca = struct.pack(">HHH", 0, 0, len(glyph1) // 2)  # short loca (indexToLocFormat=0)

    # cmap format 4 mapping 0x20..0x7E -> glyph 1 (delta = 1 - 0x20, or idRangeOffset)
    # Segment 0: start=0x20, end=0x7E, idDelta=(1 - 0x20) & 0xFFFF? No, that increments per char!
    # Map 0x20 -> 1 cleanly as a single-char range or map 0x20..0x7E using glyphIdArray.
    # Let's map 0x20..0x7E -> glyph 1 using glyphIdArray (95 entries of 1):
    seg_count = 2
    glyph_ids = [1] * (0x7E - 0x20 + 1)
    # format 4 header: 14 bytes + 2*segCount*4 + 2 + len(glyph_ids)*2
    sub_len = 16 + 8 * seg_count + 2 * len(glyph_ids)
    # idRangeOffset for seg 0 points to glyph_ids[0]: distance from idRangeOffset[0] is 2*segCount = 4 bytes
    cmap_sub = struct.pack(
        ">HHHHHHHHHHHHHH",
        4, sub_len, 0,
        seg_count * 2, 4, 1, 0,
        0x7E, 0xFFFF,  # endCode
        0,             # reservedPad
        0x20, 0xFFFF,  # startCode
        0, 1,          # idDelta
    ) + struct.pack(">HH", 4, 0) + struct.pack(f">{len(glyph_ids)}H", *glyph_ids)
    cmap = struct.pack(">HH", 0, 1) + struct.pack(">HHI", 3, 1, 12) + cmap_sub

    head_without_cs = struct.pack(
        ">IIIIHHQQhhhhHHhhh",
        0x00010000, 0x00010000, 0, 0x5F0F3CF5,
        0x000B, upem,
        0, 0,
        50, 0, 550, 700,
        0, 8, 2, 0, 0,
    )
    hhea = struct.pack(
        ">IhhhHhhhhhhhhhhhH",
        0x00010000, 800, -200, 0, 600, 50, 50, 550,
        1, 0, 0, 0, 0, 0, 0, 0, 2,
    )
    hmtx = struct.pack(">HhHh", 600, 0, 600, 50)
    maxp = struct.pack(">IHHHHHHHHHHHHHH", 0x00010000, 2, 4, 1, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0)

    # OS/2 version 4 (exact 96 bytes)
    os2 = struct.pack(
        ">HhHHHhhhhhhhhhhh10B4I4sHHHhhhHHIIhhHHH",
        4, 600, 400, 5, 0,
        650, 600, 0, 75, 650, 600, 0, 350,
        50, 300, 0,
        2, 0, 5, 3, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0,
        b"LEXW", 0x0040, 0x0020, 0x007E,
        800, -200, 0, 800, 200,
        0, 0, 500, 700, 0x0020, 0x0020, 1,
    )
    assert len(os2) == 96

    fam_utf16 = family.encode("utf-16-be")
    name = (
        struct.pack(">HHH", 0, 1, 18)
        + struct.pack(">HHHHHH", 3, 1, 0x0409, 1, len(fam_utf16), 0)
        + fam_utf16
    )
    post = struct.pack(">IIhhIIIII", 0x00030000, 0, -100, 50, 0, 0, 0, 0, 0)

    tables: Dict[bytes, bytes] = {
        b"OS/2": os2,
        b"cmap": cmap,
        b"glyf": glyf,
        b"head": head_without_cs,
        b"hhea": hhea,
        b"hmtx": hmtx,
        b"loca": loca,
        b"maxp": maxp,
        b"name": name,
        b"post": post,
    }

    sorted_tags = sorted(tables.keys())
    num_tables = len(sorted_tags)
    entry_selector = int(math.floor(math.log2(num_tables)))
    search_range = (1 << entry_selector) * 16
    range_shift = num_tables * 16 - search_range

    # Compute SFNT layout to calculate head.checkSumAdjustment
    sfnt_header = struct.pack(">IHHHH", 0x00010000, num_tables, search_range, entry_selector, range_shift)
    sfnt_offset = 12 + num_tables * 16
    sfnt_records = bytearray()
    sfnt_bodies = bytearray()
    for tag in sorted_tags:
        raw = tables[tag]
        cs = _sfnt_checksum(raw)
        sfnt_records.extend(struct.pack(">4sIII", tag, cs, sfnt_offset, len(raw)))
        padded = raw + b"\x00" * ((4 - (len(raw) % 4)) % 4)
        sfnt_bodies.extend(padded)
        sfnt_offset += len(padded)

    full_sfnt = bytes(sfnt_header + sfnt_records + sfnt_bodies)
    adj = (0xB1B0AFBA - _sfnt_checksum(full_sfnt)) & 0xFFFFFFFF
    tables[b"head"] = head_without_cs[:8] + struct.pack(">I", adj) + head_without_cs[12:]
    total_sfnt_size = len(full_sfnt)

    # Package into WOFF 1.0
    woff_dir = bytearray()
    woff_data = bytearray()
    woff_offset = 44 + num_tables * 20
    for tag in sorted_tags:
        raw = tables[tag]
        comp = zlib.compress(raw, level=6)
        stored = comp if len(comp) < len(raw) else raw
        cs = _sfnt_checksum(raw)
        woff_dir.extend(struct.pack(">4sIIII", tag, woff_offset, len(stored), len(raw), cs))
        padded = stored + b"\x00" * ((4 - (len(stored) % 4)) % 4)
        woff_data.extend(padded)
        woff_offset += len(padded)

    total_woff_len = 44 + len(woff_dir) + len(woff_data)
    woff_header = struct.pack(
        ">IIIHHIHHIIIII",
        0x774F4646,  # 'wOFF'
        0x00010000,  # TrueType flavor
        total_woff_len,
        num_tables,
        0,           # reserved
        total_sfnt_size,
        1, 0,        # major/minor version
        0, 0, 0,     # metaOffset, metaLength, metaOrigLength
        0, 0,        # privOffset, privLength
    )
    assert len(woff_header) == 44
    return woff_header + bytes(woff_dir) + bytes(woff_data)


# ---------------------------------------------------------------------------
# Pure-Python valid WebAssembly 1.0 binary module generator (Tier 4)
# ---------------------------------------------------------------------------


def _uleb128(n: int) -> bytes:
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def _wasm_section(sec_id: int, payload: bytes) -> bytes:
    return bytes([sec_id]) + _uleb128(len(payload)) + payload


def _wasm_str(s: str) -> bytes:
    b = s.encode("utf-8")
    return _uleb128(len(b)) + b


def make_wasm_module(archetype: str, seed: int) -> bytes:
    """Build a valid WebAssembly 1.0 module with exported linear memory and real functions."""
    fn_names = {
        "wasm-turnstile": ("compute_token", "verify_nonce"),
        "media-mse": ("demux_crc", "pts_rescale"),
        "wasm-canvas": ("invert_rgba", "blend_pixel"),
        "wasm-sqlite": ("page_checksum", "btree_probe"),
        "wasm-codec": ("dct_butterfly", "sad_block"),
    }
    fn0_name, fn1_name = fn_names.get(archetype, ("compute_step", "mix_hash"))

    # Type section: 2 function types:
    # type 0: (i32, i32) -> i32
    # type 1: (i32) -> i32
    type_sec = _wasm_section(
        1,
        _uleb128(2)
        + bytes([0x60, 2, 0x7F, 0x7F, 1, 0x7F])
        + bytes([0x60, 1, 0x7F, 1, 0x7F]),
    )
    # Function section: fn 0 -> type 0, fn 1 -> type 1
    func_sec = _wasm_section(3, _uleb128(2) + bytes([0, 1]))
    # Memory section: 1 memory, min=1 page (64 KiB), max=4 pages
    mem_sec = _wasm_section(5, _uleb128(1) + bytes([0x01, 1, 4]))
    # Export section: memory, fn0_name, fn1_name
    export_payload = (
        _uleb128(3)
        + _wasm_str("memory") + bytes([0x02, 0])
        + _wasm_str(fn0_name) + bytes([0x00, 0])
        + _wasm_str(fn1_name) + bytes([0x00, 1])
    )
    export_sec = _wasm_section(7, export_payload)

    # Code section:
    # fn 0(a: i32, b: i32) -> i32:
    #   stores (a ^ b) + (seed & 0x3F) at memory[0], loads memory[0], multiplies by 31, adds b
    c_seed = seed & 0x3F
    body0 = bytes([
        0x00,              # 0 local decls
        0x41, 0x00,        # i32.const 0 (addr)
        0x20, 0x00,        # local.get 0
        0x20, 0x01,        # local.get 1
        0x73,              # i32.xor
        0x41, c_seed,      # i32.const c_seed
        0x6A,              # i32.add
        0x36, 0x02, 0x00,  # i32.store align=2 offset=0
        0x41, 0x00,        # i32.const 0
        0x28, 0x02, 0x00,  # i32.load align=2 offset=0
        0x41, 0x1F,        # i32.const 31
        0x6C,              # i32.mul
        0x20, 0x01,        # local.get 1
        0x6A,              # i32.add
        0x0B,              # end
    ])

    # fn 1(x: i32) -> i32:
    #   local i: i32; acc = x; loop 8 rounds: acc = (acc * 17) ^ (i + seed)
    body1 = bytes([
        0x01, 0x01, 0x7F,  # 1 local group: 1 x i32 (local 1 = i)
        0x03, 0x40,        # loop (void)
        0x20, 0x00,        #   local.get 0 (acc)
        0x41, 0x11,        #   i32.const 17
        0x6C,              #   i32.mul
        0x20, 0x01,        #   local.get 1 (i)
        0x41, c_seed,      #   i32.const c_seed
        0x6A,              #   i32.add
        0x73,              #   i32.xor
        0x21, 0x00,        #   local.set 0
        0x20, 0x01,        #   local.get 1
        0x41, 0x01,        #   i32.const 1
        0x6A,              #   i32.add
        0x22, 0x01,        #   local.tee 1
        0x41, 0x08,        #   i32.const 8
        0x49,              #   i32.lt_u
        0x0D, 0x00,        #   br_if 0
        0x0B,              # end loop
        0x20, 0x00,        # local.get 0
        0x0B,              # end fn
    ])

    code_payload = (
        _uleb128(2)
        + _uleb128(len(body0)) + body0
        + _uleb128(len(body1)) + body1
    )
    code_sec = _wasm_section(10, code_payload)

    return b"\x00asm\x01\x00\x00\x00" + type_sec + func_sec + mem_sec + export_sec + code_sec


# ---------------------------------------------------------------------------
# Synthetic ISO BMFF fMP4 init + media segment (Tier 4 MSE)
# ---------------------------------------------------------------------------


def _mp4_box(box_type: bytes, payload: bytes) -> bytes:
    return struct.pack(">I4s", len(payload) + 8, box_type) + payload


def make_fmp4_segment(seed: int) -> bytes:
    ftyp = _mp4_box(b"ftyp", b"isom" + struct.pack(">I", 0x200) + b"isomiso5dashmp41")
    mvhd_body = struct.pack(
        ">IIIIIIHH10s9I6II",
        0, 0, 0, 1000, 1000,
        0x00010000, 0x0100, 0, b"\x00" * 10,
        0x00010000, 0, 0, 0, 0x00010000, 0, 0, 0, 0x40000000,
        0, 0, 0, 0, 0, 0, 2,
    )
    mvhd = _mp4_box(b"mvhd", mvhd_body)
    trex = _mp4_box(b"trex", struct.pack(">IIIIII", 0, 1, 1, 33, 256, 0))
    mvex = _mp4_box(b"mvex", trex)
    moov = _mp4_box(b"moov", mvhd + mvex)
    mfhd = _mp4_box(b"mfhd", struct.pack(">II", 0, 1))
    tfhd = _mp4_box(b"tfhd", struct.pack(">II", 0x020000, 1))
    trun = _mp4_box(b"trun", struct.pack(">III", 0x000001, 1, 256))
    traf = _mp4_box(b"traf", tfhd + trun)
    moof = _mp4_box(b"moof", mfhd + traf)
    frame_bytes = bytes(((i * 31 + seed * 17) & 0xFF) for i in range(256))
    mdat = _mp4_box(b"mdat", frame_bytes)
    return ftyp + moov + moof + mdat


# ---------------------------------------------------------------------------
# WARC 1.1 Writer (ISO 28500:2017)
# ---------------------------------------------------------------------------


def _det_uuid(key: str) -> str:
    return f"<urn:uuid:{uuid.uuid5(uuid.NAMESPACE_URL, key)}>"


def build_warc_record(headers: List[Tuple[str, str]], payload: bytes) -> bytes:
    lines = ["WARC/1.1"]
    for k, v in headers:
        lines.append(f"{k}: {v}")
    lines.append(f"Content-Length: {len(payload)}")
    head = ("\r\n".join(lines) + "\r\n\r\n").encode("ascii")
    return head + payload + b"\r\n\r\n"


def build_http_response_record(
    slug: str,
    target_uri: str,
    content_type: str,
    body: bytes,
    extra_headers: Optional[List[Tuple[str, str]]] = None,
    status_line: str = "HTTP/1.1 200 OK",
) -> bytes:
    http_lines = [
        status_line,
        f"Content-Type: {content_type}",
        f"Content-Length: {len(body)}",
        "X-LexWeb-Corpus: offline-v1",
    ]
    if extra_headers:
        for k, v in extra_headers:
            http_lines.append(f"{k}: {v}")
    http_payload = ("\r\n".join(http_lines) + "\r\n\r\n").encode("ascii") + body
    digest = hashlib.sha256(body).hexdigest()
    warc_headers = [
        ("WARC-Type", "response"),
        ("WARC-Target-URI", target_uri),
        ("WARC-Date", WARC_DATE),
        ("WARC-Record-ID", _det_uuid(f"{slug}:{target_uri}")),
        ("WARC-Payload-Digest", f"sha256:{digest}"),
        ("Content-Type", "application/http; msgtype=response"),
    ]
    return build_warc_record(warc_headers, http_payload)


def build_warcinfo_record(slug: str, site_url: str, filename: str) -> bytes:
    info = (
        f"software: lexweb-corpus/1.0\r\n"
        f"format: WARC File Format 1.1\r\n"
        f"conformsTo: http://bibnum.bnf.fr/WARC/WARC_ISO_28500_version1-1_latestdraft.pdf\r\n"
        f"isPartOf: lexweb-top50-daily-driver\r\n"
        f"description: Deterministic offline snapshot for {slug} ({site_url})\r\n"
    ).encode("utf-8")
    return build_warc_record(
        [
            ("WARC-Type", "warcinfo"),
            ("WARC-Date", WARC_DATE),
            ("WARC-Filename", filename),
            ("WARC-Record-ID", _det_uuid(f"warcinfo:{slug}")),
            ("Content-Type", "application/warc-fields"),
        ],
        info,
    )


# ---------------------------------------------------------------------------
# Site content + CSS + JS + deterministic 1280x800 bounding box generation
# ---------------------------------------------------------------------------

SHARED_RUNTIME_JS = """/* LexWeb Shared Immutable Vendor Runtime v4.2.0 (SHA-256 CAS candidate) */
(function(global){
  'use strict';
  var LexRuntime = {
    version: '4.2.0',
    hydrate: function(rootId, stateId) {
      var root = document.getElementById(rootId);
      var stateEl = document.getElementById(stateId);
      if (!root || !stateEl) return null;
      var state = JSON.parse(stateEl.textContent || '{}');
      root.setAttribute('data-hydrated', 'true');
      return state;
    },
    observe: function(target, onMutate) {
      if (typeof MutationObserver !== 'undefined' && target) {
        var mo = new MutationObserver(onMutate);
        mo.observe(target, { childList: true, subtree: true, attributes: true });
        return mo;
      }
      return null;
    }
  };
  global.__LEX_RUNTIME__ = LexRuntime;
})(typeof window !== 'undefined' ? window : globalThis);
""".encode("utf-8")

SHARED_UIKIT_JS = """/* LexWeb Shared Immutable UI Kit v2.1.0 (SHA-256 CAS candidate) */
(function(global){
  'use strict';
  if (typeof customElements !== 'undefined' && !customElements.get('lw-card')) {
    function LexCard() {}
    LexCard.prototype = Object.create(HTMLElement.prototype);
    LexCard.prototype.connectedCallback = function() {
      if (this.shadowRoot) return;
      var sr = this.attachShadow({ mode: 'open' });
      var title = this.getAttribute('data-title') || 'Component Card';
      var badge = this.getAttribute('data-badge') || 'LIVE';
      sr.innerHTML =
        '<style>:host{display:block;border:1px solid #cbd5e1;border-radius:6px;padding:12px;}' +
        '.hdr{display:flex;justify-content:space-between;font-weight:600;}</style>' +
        '<div class="hdr"><span>' + title + '</span><small>' + badge + '</small></div>' +
        '<slot></slot>';
    };
    customElements.define('lw-card', LexCard);
  }
  global.__LEX_UIKIT_READY__ = true;
})(typeof window !== 'undefined' ? window : globalThis);
""".encode("utf-8")


def _origin_of(url: str) -> str:
    p = urllib.parse.urlparse(url)
    return f"{p.scheme}://{p.netloc}"


def _build_css(site: Dict[str, Any]) -> Tuple[str, Dict[str, Any]]:
    """Build deterministic CSS exercising custom properties, Grid, Flexbox, dark mode, @font-face."""
    sid = site["id"]
    tier = site["tier"]
    hue = (sid * 29) % 360

    # Vary grid track dimensions slightly by archetype so every site tests distinct layout geometry
    arch = site.get("archetype", "technical-docs")
    if arch in ("link-aggregator", "news-lite"):
        sidebar_w, aside_w = 0, 240
        cols_css = "1fr 240px"
    elif arch in ("spa-ai-chat", "spa-realtime-chat", "spa-workspace"):
        sidebar_w, aside_w = 240, 260
        cols_css = "240px 1fr 260px"
    elif arch in ("directory-grid", "news-portal", "spa-commerce"):
        sidebar_w, aside_w = 200, 280
        cols_css = "200px 1fr 280px"
    else:
        sidebar_w, aside_w = 220, 260
        cols_css = "220px 1fr 260px"

    header_h = 56
    shell_pad = 16
    grid_gap = 16
    hero_h = 128
    article_h = 216
    table_h = 152
    form_h = 72
    extra_h = 176 if tier >= 3 else 0
    footer_h = 48

    css = f"""@font-face {{
  font-family: 'LexWebSans';
  src: url('/assets/font.woff') format('woff');
  font-weight: 400;
  font-style: normal;
  font-display: swap;
}}
:root {{
  --bg: #ffffff;
  --surface: #f8fafc;
  --fg: #0f172a;
  --muted: #475569;
  --border: #cbd5e1;
  --accent: hsl({hue}, 70%, 42%);
  --header-h: {header_h}px;
  --grid-gap: {grid_gap}px;
}}
@media (prefers-color-scheme: dark) {{
  :root {{
    --bg: #0b1120;
    --surface: #1e293b;
    --fg: #f1f5f9;
    --muted: #94a3b8;
    --border: #334155;
    --accent: hsl({hue}, 78%, 62%);
  }}
}}
* {{ box-sizing: border-box; margin: 0; padding: 0; }}
html, body {{
  width: 1280px;
  background: var(--bg);
  color: var(--fg);
  font-family: 'LexWebSans', sans-serif;
  font-size: 14px;
  line-height: 1.45;
}}
#site-header {{
  display: flex;
  align-items: center;
  justify-content: space-between;
  width: 1280px;
  height: var(--header-h);
  padding: 0 16px;
  background: var(--surface);
  border-bottom: 1px solid var(--border);
}}
.brand-row {{ display: flex; align-items: center; gap: 10px; }}
.nav-links {{ display: flex; list-style: none; gap: 16px; }}
.nav-links a {{ color: var(--accent); text-decoration: none; font-weight: 600; }}
#layout-shell {{
  display: grid;
  grid-template-columns: {cols_css};
  gap: var(--grid-gap);
  width: 1280px;
  padding: {shell_pad}px;
}}
#sidebar-nav {{
  background: var(--surface);
  border: 1px solid var(--border);
  padding: 12px;
  height: 580px;
}}
#main-content {{
  display: flex;
  flex-direction: column;
  gap: 16px;
}}
#hero-banner {{
  display: flex;
  align-items: center;
  gap: 16px;
  height: {hero_h}px;
  padding: 16px;
  background: var(--surface);
  border: 1px solid var(--border);
}}
#primary-article {{
  height: {article_h}px;
  padding: 16px;
  background: var(--bg);
  border: 1px solid var(--border);
  overflow: hidden;
}}
#data-table {{
  width: 100%;
  height: {table_h}px;
  border-collapse: collapse;
  border: 1px solid var(--border);
}}
#data-table th, #data-table td {{
  padding: 6px 10px;
  border: 1px solid var(--border);
  text-align: left;
}}
#interactive-form {{
  display: flex;
  align-items: center;
  gap: 12px;
  height: {form_h}px;
  padding: 12px 16px;
  background: var(--surface);
  border: 1px solid var(--border);
}}
#spa-stage {{
  display: flex;
  align-items: center;
  gap: 16px;
  height: {extra_h}px;
  padding: 12px;
  background: var(--surface);
  border: 1px solid var(--border);
}}
#rail-aside {{
  display: flex;
  flex-direction: column;
  gap: 12px;
  background: var(--surface);
  border: 1px solid var(--border);
  padding: 12px;
  height: 580px;
}}
#site-footer {{
  display: flex;
  align-items: center;
  justify-content: space-between;
  width: 1280px;
  height: {footer_h}px;
  padding: 0 16px;
  background: var(--surface);
  border-top: 1px solid var(--border);
}}
.ad-pixel {{ width: 1px; height: 1px; display: block; }}
"""

    geom = {
        "sidebar_w": sidebar_w,
        "aside_w": aside_w,
        "header_h": header_h,
        "shell_pad": shell_pad,
        "grid_gap": grid_gap,
        "hero_h": hero_h,
        "article_h": article_h,
        "table_h": table_h,
        "form_h": form_h,
        "extra_h": extra_h,
        "footer_h": footer_h,
    }
    return css, geom


def _compute_deterministic_boxes(site: Dict[str, Any], geom: Dict[str, Any]) -> List[Dict[str, Any]]:
    """Compute exact 1280x800 CSS border-box layout geometry matching _build_css()."""
    header_h = float(geom["header_h"])
    pad = float(geom["shell_pad"])
    gap = float(geom["grid_gap"])
    sidebar_w = float(geom["sidebar_w"])
    aside_w = float(geom["aside_w"])
    hero_h = float(geom["hero_h"])
    article_h = float(geom["article_h"])
    table_h = float(geom["table_h"])
    form_h = float(geom["form_h"])
    extra_h = float(geom["extra_h"])
    footer_h = float(geom["footer_h"])
    tier = site["tier"]

    inner_w = float(VIEWPORT_W) - 2.0 * pad
    if sidebar_w > 0:
        main_x = pad + sidebar_w + gap
        main_w = inner_w - sidebar_w - aside_w - 2.0 * gap
    else:
        main_x = pad
        main_w = inner_w - aside_w - gap
    aside_x = main_x + main_w + gap

    shell_y = header_h
    col_y = shell_y + pad

    main_blocks_h = hero_h + gap + article_h + gap + table_h + gap + form_h
    if tier >= 3:
        main_blocks_h += gap + extra_h
    content_h = max(580.0, main_blocks_h)
    shell_h = content_h + 2.0 * pad
    footer_y = shell_y + shell_h

    boxes: List[Dict[str, Any]] = [
        {"selector": "#site-header", "tag": "header", "x": 0.0, "y": 0.0, "width": 1280.0, "height": header_h},
        {"selector": "#layout-shell", "tag": "div", "x": 0.0, "y": shell_y, "width": 1280.0, "height": shell_h},
    ]
    if sidebar_w > 0:
        boxes.append(
            {"selector": "#sidebar-nav", "tag": "nav", "x": pad, "y": col_y, "width": sidebar_w, "height": 580.0}
        )

    boxes.append(
        {"selector": "#main-content", "tag": "main", "x": main_x, "y": col_y, "width": main_w, "height": main_blocks_h}
    )

    cur_y = col_y
    boxes.append(
        {"selector": "#hero-banner", "tag": "section", "x": main_x, "y": cur_y, "width": main_w, "height": hero_h}
    )
    boxes.append(
        {"selector": "#hero-jpeg", "tag": "img", "x": main_x + 16.0, "y": cur_y + 16.0, "width": 128.0, "height": 96.0}
    )
    cur_y += hero_h + gap

    boxes.append(
        {"selector": "#primary-article", "tag": "article", "x": main_x, "y": cur_y, "width": main_w, "height": article_h}
    )
    cur_y += article_h + gap

    boxes.append(
        {"selector": "#data-table", "tag": "table", "x": main_x, "y": cur_y, "width": main_w, "height": table_h}
    )
    cur_y += table_h + gap

    boxes.append(
        {"selector": "#interactive-form", "tag": "form", "x": main_x, "y": cur_y, "width": main_w, "height": form_h}
    )
    cur_y += form_h + gap

    if tier >= 3:
        boxes.append(
            {"selector": "#spa-stage", "tag": "section", "x": main_x, "y": cur_y, "width": main_w, "height": extra_h}
        )
        if site.get("archetype") == "media-mse":
            boxes.append(
                {"selector": "#mse-video", "tag": "video", "x": main_x + 12.0, "y": cur_y + 12.0, "width": 260.0, "height": 152.0}
            )
        else:
            boxes.append(
                {"selector": "#spa-canvas", "tag": "canvas", "x": main_x + 12.0, "y": cur_y + 12.0, "width": 260.0, "height": 152.0}
            )

    boxes.append(
        {"selector": "#rail-aside", "tag": "aside", "x": aside_x, "y": col_y, "width": aside_w, "height": 580.0}
    )
    boxes.append(
        {"selector": "#aside-png", "tag": "img", "x": aside_x + 12.0, "y": col_y + 12.0, "width": 64.0, "height": 48.0}
    )
    boxes.append(
        {"selector": "#aside-webp", "tag": "img", "x": aside_x + 12.0, "y": col_y + 72.0, "width": 64.0, "height": 48.0}
    )
    boxes.append(
        {"selector": "#site-footer", "tag": "footer", "x": 0.0, "y": footer_y, "width": 1280.0, "height": footer_h}
    )
    return boxes


def _build_tier2_js(site: Dict[str, Any]) -> bytes:
    slug = site["slug"]
    return f"""/* Tier-2 Interactive DOM + ES2020 payload for {slug} */
(function(){{
  'use strict';
  const rows = Array.from(document.querySelectorAll('#data-table tbody tr'));
  const statusEl = document.getElementById('status-badge');
  const form = document.getElementById('interactive-form');
  const input = document.getElementById('filter-input');

  function applyFilter(query) {{
    var q = (query || '').trim().toLowerCase();
    var visible = 0;
    for (var i = 0; i < rows.length; i++) {{
      var row = rows[i];
      var match = !q || row.textContent.toLowerCase().includes(q);
      row.classList.toggle('is-hidden', !match);
      if (match) visible += 1;
    }}
    if (statusEl) statusEl.textContent = 'Visible rows: ' + visible;
    try {{ localStorage.setItem('lexweb:{slug}:q', q); }} catch (_) {{}}
  }}

  if (form && input) {{
    form.addEventListener('submit', function(ev) {{
      ev.preventDefault();
      applyFilter(input.value);
      try {{ history.pushState({{ q: input.value }}, '', '?filter=' + encodeURIComponent(input.value)); }} catch (_) {{}}
    }});
  }}

  if (typeof fetch === 'function') {{
    fetch('/api/items.json')
      .then(function(r) {{ return r.json(); }})
      .then(function(data) {{
        if (statusEl && data && Array.isArray(data.items)) {{
          statusEl.textContent = 'Loaded ' + data.items.length + ' items (' + data.slug + ')';
        }}
      }})
      .catch(function() {{}});
  }}
  applyFilter('');
}})();
""".encode("utf-8")


def _build_tier3_js(site: Dict[str, Any]) -> bytes:
    slug = site["slug"]
    return f"""/* Tier-3 SPA Hydration, Streaming, Observers, Shadow DOM & Canvas2D for {slug} */
(function(){{
  'use strict';
  const state = window.__LEX_RUNTIME__
    ? window.__LEX_RUNTIME__.hydrate('spa-stage', '__INITIAL_STATE__')
    : {{ slug: '{slug}', count: 3 }};

  const out = document.getElementById('stream-output');
  const stage = document.getElementById('spa-stage');

  if (window.__LEX_RUNTIME__ && stage) {{
    window.__LEX_RUNTIME__.observe(stage, function(muts) {{
      stage.setAttribute('data-mutations', String(muts.length));
    }});
  }}
  if (typeof ResizeObserver !== 'undefined' && stage) {{
    var ro = new ResizeObserver(function(entries) {{
      for (var i = 0; i < entries.length; i++) stage.setAttribute('data-w', String(Math.round(entries[i].contentRect.width)));
    }});
    ro.observe(stage);
  }}
  if (typeof IntersectionObserver !== 'undefined' && stage) {{
    var io = new IntersectionObserver(function(entries) {{
      if (entries[0]) stage.setAttribute('data-visible', String(entries[0].isIntersecting));
    }});
    io.observe(stage);
  }}

  var canvas = document.getElementById('spa-canvas');
  if (canvas && canvas.getContext) {{
    var ctx = canvas.getContext('2d');
    if (ctx) {{
      ctx.fillStyle = '#0f172a';
      ctx.fillRect(0, 0, canvas.width, canvas.height);
      ctx.fillStyle = '#38bdf8';
      ctx.fillRect(16, 20, 96, 48);
      ctx.strokeStyle = '#f8fafc';
      ctx.strokeRect(128, 20, 110, 48);
      ctx.beginPath();
      ctx.arc(180, 110, 26, 0, Math.PI * 2);
      ctx.fill();
    }}
  }}

  if (typeof fetch === 'function' && out) {{
    fetch('/api/stream').then(function(resp) {{
      if (resp.body && resp.body.getReader) {{
        var reader = resp.body.getReader();
        var dec = new TextDecoder();
        var acc = '';
        function pump() {{
          return reader.read().then(function(chunk) {{
            if (chunk.done) {{
              out.textContent = 'Streamed ' + acc.length + ' bytes for ' + (state ? state.slug : '{slug}');
              return;
            }}
            acc += dec.decode(chunk.value, {{ stream: true }});
            return pump();
          }});
        }}
        return pump();
      }} else {{
        return resp.text().then(function(txt) {{
          out.textContent = 'Streamed ' + txt.length + ' bytes';
        }});
      }}
    }}).catch(function() {{}});
  }}
}})();
""".encode("utf-8")


def _build_tier4_js(site: Dict[str, Any]) -> bytes:
    slug = site["slug"]
    arch = site.get("archetype", "wasm-bench")
    export_map = {
        "wasm-turnstile": ("compute_token", "verify_nonce"),
        "media-mse": ("demux_crc", "pts_rescale"),
        "wasm-canvas": ("invert_rgba", "blend_pixel"),
        "wasm-sqlite": ("page_checksum", "btree_probe"),
        "wasm-codec": ("dct_butterfly", "sad_block"),
    }
    fn0, fn1 = export_map.get(arch, ("compute_step", "mix_hash"))
    mse_snippet = ""
    if arch in ("media-mse", "wasm-codec"):
        mse_snippet = """
  if (typeof MediaSource !== 'undefined') {
    fetch('/media/init-seg0.mp4').then(function(r) { return r.arrayBuffer(); }).then(function(buf) {
      var el = document.getElementById('wasm-result');
      if (el) el.setAttribute('data-mse-bytes', String(buf.byteLength));
    }).catch(function() {});
  }
"""
    return f"""/* Tier-4 WebAssembly + MSE payload for {slug} ({arch}) */
(function(){{
  'use strict';
  var out = document.getElementById('wasm-result');
  if (typeof WebAssembly !== 'undefined' && typeof fetch === 'function') {{
    fetch('/assets/module.wasm')
      .then(function(r) {{ return r.arrayBuffer(); }})
      .then(function(bytes) {{ return WebAssembly.instantiate(bytes, {{}}); }})
      .then(function(res) {{
        var exp = res.instance.exports;
        var v0 = exp.{fn0}(1337, 42);
        var v1 = exp.{fn1}(v0);
        var mem = new Uint32Array(exp.memory.buffer, 0, 4);
        if (out) out.textContent = '{fn0}=' + v0 + ' {fn1}=' + v1 + ' mem0=' + mem[0];
      }})
      .catch(function() {{}});
  }}{mse_snippet}
}})();
""".encode("utf-8")


def _build_html(site: Dict[str, Any], geom: Dict[str, Any], has_secondary_css: bool) -> str:
    sid = site["id"]
    slug = site["slug"]
    name = site["name"]
    tier = site["tier"]
    arch = site.get("archetype", "technical-docs")
    sidebar_html = ""
    if geom["sidebar_w"] > 0:
        sidebar_html = f"""    <nav id="sidebar-nav" aria-label="Section navigation">
      <h2>Sections</h2>
      <ul>
        <li><a href="#hero-banner">Overview</a></li>
        <li><a href="#primary-article">Documentation</a></li>
        <li><a href="#data-table">Metrics</a></li>
        <li><a href="#interactive-form">Controls</a></li>
      </ul>
    </nav>"""

    secondary_css_link = (
        '\n  <link rel="stylesheet" href="/assets/theme.css">' if has_secondary_css else ""
    )

    extra_stage = ""
    if tier >= 3:
        state_json = json.dumps({"id": sid, "slug": slug, "tier": tier, "archetype": arch})
        media_el = (
            '<video id="mse-video" width="260" height="152" muted playsinline></video>'
            if arch == "media-mse"
            else '<canvas id="spa-canvas" width="260" height="152"></canvas>'
        )
        wasm_line = '<div id="wasm-result">wasm:pending</div>' if tier == 4 else ""
        extra_stage = f"""      <section id="spa-stage">
        {media_el}
        <lw-card data-title="{name} Live Panel" data-badge="T{tier}">
          <p id="stream-output">Hydrating {slug}...</p>
          {wasm_line}
        </lw-card>
        <script id="__INITIAL_STATE__" type="application/json">{state_json}</script>
      </section>"""

    scripts: List[str] = [
        f'  <script async src="{u}"></script>' for u in TRACKER_URLS
    ]
    if tier >= 2:
        scripts.append('  <script defer src="/assets/app.js"></script>')
    if tier >= 3:
        scripts.append(f'  <script defer src="{SHARED_IMMUTABLE_RUNTIME_URL}"></script>')
        scripts.append(f'  <script defer src="{SHARED_IMMUTABLE_UIKIT_URL}"></script>')
        scripts.append('  <script defer src="/assets/spa-app.js"></script>')
    if tier == 4:
        scripts.append('  <script defer src="/assets/wasm-app.js"></script>')

    return f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{name} — LexWeb Top-50 Corpus (Tier {tier})</title>
  <link rel="stylesheet" href="/assets/style.css">{secondary_css_link}
</head>
<body data-site="{slug}" data-tier="{tier}" data-archetype="{arch}">
  <header id="site-header" class="top-nav">
    <div class="brand-row">
      <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true">
        <rect x="2" y="2" width="20" height="20" rx="4" fill="currentColor" opacity="0.18"/>
        <path d="M6 12h12M12 6v12" stroke="currentColor" stroke-width="2"/>
      </svg>
      <strong>{name}</strong>
    </div>
    <ul class="nav-links">
      <li><a href="/">Home</a></li>
      <li><a href="/docs">Docs</a></li>
      <li><a href="/feed">Feed</a></li>
      <li><a href="/about">About</a></li>
    </ul>
  </header>
  <div id="layout-shell" class="grid-shell">
{sidebar_html}
    <main id="main-content">
      <section id="hero-banner">
        <img id="hero-jpeg" src="/assets/hero.jpg" width="128" height="96" alt="{name} hero image">
        <div>
          <h1>{name}</h1>
          <p>Deterministic offline corpus fixture #{sid} ({arch}, Tier {tier}) exercising HTML5, CSS Grid/Flexbox, custom properties, WebFonts, and image codecs.</p>
          <span id="status-badge">Ready</span>
        </div>
      </section>
      <article id="primary-article">
        <h2>Primary Content</h2>
        <p>LexWeb targets sub-16 MiB Tier-1 RSS and sub-16 ms cold layout while accurately rendering modern web specifications including CSS Grid, Flexbox, dark mode media queries, and inline SVG graphics.</p>
        <p>This snapshot models {name} ({site["url"]}) with deterministic subresources, third-party ad/tracker references for EasyList verification, and multi-codec image assets (PNG, baseline JPEG, WebP VP8L).</p>
      </article>
      <table id="data-table">
        <thead>
          <tr><th>Metric</th><th>Budget</th><th>Tier</th></tr>
        </thead>
        <tbody>
          <tr><td>Peak RSS</td><td>{site["rss_cap_mib"]} MiB</td><td>T{tier}</td></tr>
          <tr><td>Cold Layout</td><td>{site["layout_cap_ms"]} ms</td><td>T{tier}</td></tr>
          <tr><td>Idle Wakeups</td><td>0 / sec</td><td>All</td></tr>
        </tbody>
      </table>
      <form id="interactive-form" action="/search" method="get">
        <label for="filter-input">Filter:</label>
        <input id="filter-input" name="q" type="search" placeholder="Search {name}...">
        <button type="submit">Apply</button>
      </form>
{extra_stage}
    </main>
    <aside id="rail-aside">
      <img id="aside-png" src="/assets/thumb.png" width="64" height="48" alt="PNG thumbnail">
      <img id="aside-webp" src="/assets/badge.webp" width="64" height="48" alt="WebP VP8L badge">
      <svg width="200" height="48" viewBox="0 0 200 48" aria-label="Sparkline">
        <polyline fill="none" stroke="currentColor" stroke-width="2" points="4,40 44,28 84,32 124,14 164,18 196,8"/>
      </svg>
      <img class="ad-pixel" src="{TRACKER_PIXEL_URL}" width="1" height="1" alt="">
    </aside>
  </div>
  <footer id="site-footer">
    <span>LexWeb Corpus Snapshot: {slug}</span>
    <span>Viewport 1280x800</span>
  </footer>
{chr(10).join(scripts)}
</body>
</html>
"""


def _extract_chromium_boxes_from_html(
    html_text: str, css_text: str, chromium_bin: str
) -> Optional[List[Dict[str, Any]]]:
    """Optional helper: render inline HTML+CSS in headless Chromium and read real DOM rects."""
    probe_js = """
    <script>
    window.addEventListener('load', () => {
      const sels = ['#site-header','#layout-shell','#sidebar-nav','#main-content','#hero-banner',
        '#hero-jpeg','#primary-article','#data-table','#interactive-form','#spa-stage',
        '#spa-canvas','#mse-video','#rail-aside','#aside-png','#aside-webp','#site-footer'];
      const boxes = [];
      for (const s of sels) {
        const el = document.querySelector(s);
        if (!el) continue;
        const r = el.getBoundingClientRect();
        boxes.push({selector: s, tag: el.tagName.toLowerCase(),
          x: Math.round(r.x * 10) / 10, y: Math.round(r.y * 10) / 10,
          width: Math.round(r.width * 10) / 10, height: Math.round(r.height * 10) / 10});
      }
      const out = document.createElement('script');
      out.id = '__LEXWEB_BOXES__';
      out.type = 'application/json';
      out.textContent = JSON.stringify(boxes);
      document.body.appendChild(out);
    });
    </script>
    """
    inlined = html_text.replace(
        '<link rel="stylesheet" href="/assets/style.css">',
        f"<style>{css_text}</style>",
    ).replace("</body>", probe_js + "</body>")

    with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False, encoding="utf-8") as tf:
        tf.write(inlined)
        tmp_path = tf.name
    try:
        proc = subprocess.run(
            [
                chromium_bin,
                "--headless",
                "--disable-gpu",
                "--no-sandbox",
                f"--window-size={VIEWPORT_W},{VIEWPORT_H}",
                "--dump-dom",
                f"file://{tmp_path}",
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=20,
            check=True,
        )
        dom = proc.stdout.decode("utf-8", errors="replace")
        marker = '<script id="__LEXWEB_BOXES__" type="application/json">'
        idx = dom.find(marker)
        if idx == -1:
            return None
        end = dom.find("</script>", idx)
        if end == -1:
            return None
        return json.loads(dom[idx + len(marker) : end])
    except Exception:
        return None
    finally:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass


def generate_offline_site(
    site: Dict[str, Any],
    shared_woff: bytes,
    use_chromium_boxes: bool = False,
    chromium_bin: str = "/usr/bin/chromium",
) -> Tuple[Path, Path, int]:
    sid = site["id"]
    slug = site["slug"]
    url = site["url"]
    tier = site["tier"]
    origin = _origin_of(url)

    WARC_DIR.mkdir(parents=True, exist_ok=True)
    REF_DIR.mkdir(parents=True, exist_ok=True)

    warc_path = CORPUS_DIR / site["warc_file"]
    ref_path = CORPUS_DIR / site["ref_boxes_file"]

    css_text, geom = _build_css(site)
    has_secondary_css = (sid % 5 == 0)
    html_text = _build_html(site, geom, has_secondary_css)

    records = bytearray()
    records.extend(build_warcinfo_record(slug, url, warc_path.name))

    # 1. Primary HTML5 document
    records.extend(
        build_http_response_record(
            slug, url, "text/html; charset=utf-8", html_text.encode("utf-8")
        )
    )

    # 2. External CSS stylesheet (alternating gzip and Brotli across sites)
    css_bytes = css_text.encode("utf-8")
    use_br = (sid % 2 == 0)
    if use_br:
        enc_css = compress_brotli(css_bytes)
        css_enc_hdr = [("Content-Encoding", "br"), ("Vary", "Accept-Encoding")]
    else:
        enc_css = compress_gzip(css_bytes)
        css_enc_hdr = [("Content-Encoding", "gzip"), ("Vary", "Accept-Encoding")]
    records.extend(
        build_http_response_record(
            slug, f"{origin}/assets/style.css", "text/css; charset=utf-8", enc_css, css_enc_hdr
        )
    )

    if has_secondary_css:
        theme_css = f"/* secondary theme for {slug} */\n:root {{ --accent-alt: #0ea5e9; }}\n".encode("utf-8")
        if use_br:
            records.extend(
                build_http_response_record(
                    slug,
                    f"{origin}/assets/theme.css",
                    "text/css; charset=utf-8",
                    compress_gzip(theme_css),
                    [("Content-Encoding", "gzip")],
                )
            )
        else:
            records.extend(
                build_http_response_record(
                    slug,
                    f"{origin}/assets/theme.css",
                    "text/css; charset=utf-8",
                    compress_brotli(theme_css),
                    [("Content-Encoding", "br")],
                )
            )

    # 3. Valid PNG (64x48), Baseline JPEG (128x96), and WebP VP8L (64x48)
    records.extend(
        build_http_response_record(
            slug, f"{origin}/assets/thumb.png", "image/png", make_png(64, 48, sid)
        )
    )
    records.extend(
        build_http_response_record(
            slug, f"{origin}/assets/hero.jpg", "image/jpeg", make_jpeg(128, 96, sid)
        )
    )
    records.extend(
        build_http_response_record(
            slug, f"{origin}/assets/badge.webp", "image/webp", make_webp_vp8l(64, 48, sid)
        )
    )

    # 4. Valid WOFF 1.0 font
    records.extend(
        build_http_response_record(
            slug,
            f"{origin}/assets/font.woff",
            "font/woff",
            shared_woff,
            [("Cache-Control", "public, max-age=31536000, immutable")],
        )
    )

    # 5. Third-party ad/tracker stubs (so EasyList blocks them when active, or serves stub if disabled)
    for t_url in TRACKER_URLS:
        stub = f"/* third-party tracker stub: {t_url} */\nwindow.__tracker_hits=(window.__tracker_hits||0)+1;\n".encode("utf-8")
        records.extend(
            build_http_response_record(slug, t_url, "application/javascript; charset=utf-8", stub)
        )
    records.extend(
        build_http_response_record(
            slug, TRACKER_PIXEL_URL, "image/png", make_png(2, 2, sid)
        )
    )

    # 6. Tier-2 interactive DOM JS + JSON API
    if tier >= 2:
        records.extend(
            build_http_response_record(
                slug, f"{origin}/assets/app.js", "application/javascript; charset=utf-8", _build_tier2_js(site)
            )
        )
        api_json = json.dumps(
            {
                "slug": slug,
                "tier": tier,
                "items": [
                    {"id": 1, "title": f"{site['name']} Item A", "score": 98},
                    {"id": 2, "title": f"{site['name']} Item B", "score": 87},
                    {"id": 3, "title": f"{site['name']} Item C", "score": 76},
                ],
            }
        ).encode("utf-8")
        records.extend(
            build_http_response_record(slug, f"{origin}/api/items.json", "application/json", api_json)
        )

    # 7. Tier-3 SPA hydration, shared immutable vendor bundles (CAS), SSE stream
    if tier >= 3:
        immutable_hdr = [("Cache-Control", "public, max-age=31536000, immutable")]
        records.extend(
            build_http_response_record(
                slug,
                SHARED_IMMUTABLE_RUNTIME_URL,
                "application/javascript; charset=utf-8",
                SHARED_RUNTIME_JS,
                immutable_hdr,
            )
        )
        records.extend(
            build_http_response_record(
                slug,
                SHARED_IMMUTABLE_UIKIT_URL,
                "application/javascript; charset=utf-8",
                SHARED_UIKIT_JS,
                immutable_hdr,
            )
        )
        records.extend(
            build_http_response_record(
                slug,
                f"{origin}/assets/spa-app.js",
                "application/javascript; charset=utf-8",
                _build_tier3_js(site),
            )
        )
        sse = (
            f"event: token\ndata: {{\"slug\":\"{slug}\",\"seq\":1,\"chunk\":\"hello\"}}\n\n"
            f"event: token\ndata: {{\"slug\":\"{slug}\",\"seq\":2,\"chunk\":\" lexweb\"}}\n\n"
            f"event: done\ndata: {{\"ok\":true}}\n\n"
        ).encode("utf-8")
        records.extend(
            build_http_response_record(slug, f"{origin}/api/stream", "text/event-stream; charset=utf-8", sse)
        )

    # 8. Tier-4 WASM module + synthetic fMP4 MSE media segment
    if tier == 4:
        wasm_bytes = make_wasm_module(site.get("archetype", "wasm-bench"), sid)
        records.extend(
            build_http_response_record(slug, f"{origin}/assets/module.wasm", "application/wasm", wasm_bytes)
        )
        records.extend(
            build_http_response_record(
                slug,
                f"{origin}/assets/wasm-app.js",
                "application/javascript; charset=utf-8",
                _build_tier4_js(site),
            )
        )
        if site.get("archetype") in ("media-mse", "wasm-codec"):
            records.extend(
                build_http_response_record(
                    slug, f"{origin}/media/init-seg0.mp4", "video/mp4", make_fmp4_segment(sid)
                )
            )

    warc_path.write_bytes(bytes(records))

    boxes = None
    source = "deterministic-css-box-model"
    if use_chromium_boxes and os.path.exists(chromium_bin):
        boxes = _extract_chromium_boxes_from_html(html_text, css_text, chromium_bin)
        if boxes:
            source = "chromium-headless-offline"
    if not boxes:
        boxes = _compute_deterministic_boxes(site, geom)

    ref_doc = {
        "slug": slug,
        "name": site["name"],
        "url": url,
        "tier": tier,
        "viewport": {"width": VIEWPORT_W, "height": VIEWPORT_H},
        "source": source,
        "boxes": boxes,
    }
    ref_path.write_text(json.dumps(ref_doc, indent=2) + "\n", encoding="utf-8")
    return warc_path, ref_path, len(records)


# ---------------------------------------------------------------------------
# Mode A: Live capture using headless Chromium (--record)
# ---------------------------------------------------------------------------


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def record_live_site(site: Dict[str, Any], chromium_bin: str) -> Tuple[Path, Path, int]:
    """Capture live HTML + getBoundingClientRect() reference boxes via headless Chromium."""
    slug = site["slug"]
    url = site["url"]
    tier = site["tier"]

    if not os.path.exists(chromium_bin):
        raise RuntimeError(f"Chromium binary not found at {chromium_bin}")

    WARC_DIR.mkdir(parents=True, exist_ok=True)
    REF_DIR.mkdir(parents=True, exist_ok=True)
    warc_path = CORPUS_DIR / site["warc_file"]
    ref_path = CORPUS_DIR / site["ref_boxes_file"]

    # Step 1: Dump rendered DOM via headless Chromium
    proc = subprocess.run(
        [
            chromium_bin,
            "--headless",
            "--disable-gpu",
            "--no-sandbox",
            f"--window-size={VIEWPORT_W},{VIEWPORT_H}",
            "--virtual-time-budget=5000",
            "--dump-dom",
            url,
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=30,
        check=True,
    )
    html_bytes = proc.stdout

    # Step 2: Write WARC 1.1 with captured primary document
    records = bytearray()
    records.extend(build_warcinfo_record(slug, url, warc_path.name))
    records.extend(
        build_http_response_record(slug, url, "text/html; charset=utf-8", html_bytes)
    )
    warc_path.write_bytes(bytes(records))

    # Step 3: Extract semantic element bounding boxes from rendered snapshot in headless Chromium
    html_str = html_bytes.decode("utf-8", errors="replace")
    probe = """<script>
    window.addEventListener('load', () => {
      const tags = 'header,nav,main,article,section,aside,footer,h1,h2,table,form,img,canvas,video';
      const nodes = Array.from(document.querySelectorAll(tags)).slice(0, 64);
      const boxes = nodes.map((el, i) => {
        const r = el.getBoundingClientRect();
        const sel = el.id ? ('#' + el.id) : (el.tagName.toLowerCase() + ':nth-of-type(' + (i+1) + ')');
        return {selector: sel, tag: el.tagName.toLowerCase(),
          x: Math.round(r.x*10)/10, y: Math.round(r.y*10)/10,
          width: Math.round(r.width*10)/10, height: Math.round(r.height*10)/10};
      }).filter(b => b.width > 0 && b.height > 0);
      const s = document.createElement('script');
      s.id = '__LEXWEB_BOXES__';
      s.type = 'application/json';
      s.textContent = JSON.stringify(boxes);
      document.body.appendChild(s);
    });
    </script>"""
    inlined = (
        html_str.replace("</body>", probe + "</body>")
        if "</body>" in html_str
        else (html_str + probe)
    )
    boxes: List[Dict[str, Any]] = []
    with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False, encoding="utf-8") as tf:
        tf.write(inlined)
        tmp_path = tf.name
    try:
        p2 = subprocess.run(
            [
                chromium_bin,
                "--headless",
                "--disable-gpu",
                "--no-sandbox",
                f"--window-size={VIEWPORT_W},{VIEWPORT_H}",
                "--dump-dom",
                f"file://{tmp_path}",
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=25,
            check=True,
        )
        dom2 = p2.stdout.decode("utf-8", errors="replace")
        marker = '<script id="__LEXWEB_BOXES__" type="application/json">'
        idx = dom2.find(marker)
        if idx != -1:
            end = dom2.find("</script>", idx)
            if end != -1:
                boxes = json.loads(dom2[idx + len(marker) : end])
    finally:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass

    ref_doc = {
        "slug": slug,
        "name": site["name"],
        "url": url,
        "tier": tier,
        "viewport": {"width": VIEWPORT_W, "height": VIEWPORT_H},
        "source": "chromium-headless-live",
        "boxes": boxes,
    }
    ref_path.write_text(json.dumps(ref_doc, indent=2) + "\n", encoding="utf-8")
    return warc_path, ref_path, len(records)


# ---------------------------------------------------------------------------
# CLI Entrypoint
# ---------------------------------------------------------------------------


def load_sites(manifest_path: Path, slug_filter: Optional[str] = None) -> List[Dict[str, Any]]:
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    sites = data["sites"] if isinstance(data, dict) else data
    if slug_filter:
        matched = [s for s in sites if s["slug"] == slug_filter]
        if not matched:
            raise SystemExit(f"Error: site slug '{slug_filter}' not found in {manifest_path}")
        return matched
    return sites


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="LexWeb Top-50 WARC 1.1 corpus recorder & offline generator"
    )
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument(
        "--generate-offline",
        action="store_true",
        help="Deterministically generate offline WARC/1.1 archives and reference boxes",
    )
    mode.add_argument(
        "--record",
        action="store_true",
        help="Capture live sites via headless Chromium into WARC/1.1 + ref boxes",
    )
    parser.add_argument("--site", type=str, default=None, help="Limit to a single site slug")
    parser.add_argument(
        "--manifest",
        type=Path,
        default=MANIFEST_PATH,
        help="Path to sites_top50.json",
    )
    parser.add_argument(
        "--chromium",
        type=str,
        default="/usr/bin/chromium",
        help="Path to Chromium binary (default: /usr/bin/chromium)",
    )
    parser.add_argument(
        "--use-chromium-boxes",
        action="store_true",
        help="When generating offline corpus, measure reference boxes using headless Chromium",
    )
    args = parser.parse_args(argv)

    sites = load_sites(args.manifest, args.site)
    total_bytes = 0
    tier_counts = {1: 0, 2: 0, 3: 0, 4: 0}

    if args.generate_offline:
        shared_woff = make_woff1("LexWebSans")
        for site in sites:
            warc_path, ref_path, nbytes = generate_offline_site(
                site,
                shared_woff=shared_woff,
                use_chromium_boxes=args.use_chromium_boxes,
                chromium_bin=args.chromium,
            )
            total_bytes += nbytes
            tier_counts[site["tier"]] = tier_counts.get(site["tier"], 0) + 1
        print(
            f"[lexweb-corpus] Generated {len(sites)} WARC/1.1 archives + ref box files "
            f"(T1={tier_counts[1]}, T2={tier_counts[2]}, T3={tier_counts[3]}, T4={tier_counts[4]}) "
            f"total={total_bytes:,} bytes ({total_bytes / (1024 * 1024):.2f} MiB)"
        )
        return 0

    if args.record:
        for site in sites:
            warc_path, ref_path, nbytes = record_live_site(site, args.chromium)
            total_bytes += nbytes
            print(f"[lexweb-corpus] Recorded {site['slug']} -> {warc_path} ({nbytes:,} bytes)")
        print(f"[lexweb-corpus] Recorded {len(sites)} site(s), total={total_bytes:,} bytes")
        return 0

    return 1


if __name__ == "__main__":
    raise SystemExit(main())
