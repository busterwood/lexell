#!/usr/bin/env python3
"""lexpack.py -- Pack ELF64 binaries or rootfs trees into deduplicated 64 KiB LexCAS chunks & LexManifest."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import sys

CHUNK_SIZE = 65536


def pack_path(input_path: Path, out_cas_dir: Path) -> dict:
    chunks_dir = out_cas_dir / "chunks"
    manifests_dir = out_cas_dir / "manifests"
    chunks_dir.mkdir(parents=True, exist_ok=True)
    manifests_dir.mkdir(parents=True, exist_ok=True)

    if input_path.is_file():
        entries = [(input_path.name, input_path)]
    elif input_path.is_dir():
        entries = [
            (str(p.relative_to(input_path)), p)
            for p in sorted(input_path.rglob("*"))
            if p.is_file()
        ]
    else:
        raise FileNotFoundError(f"Input path not found: {input_path}")

    manifest_files = []
    total_chunks = 0
    new_chunks = 0
    dedup_chunks = 0
    total_bytes = 0
    dedup_bytes = 0

    for rel_path, fpath in entries:
        data = fpath.read_bytes()
        st_mode = os.stat(fpath).st_mode & 0o777
        if input_path.is_file() and (st_mode & 0o111) == 0:
            st_mode = 0o755
        file_chunks = []
        off = 0
        while off < len(data) or (len(data) == 0 and off == 0):
            chunk = data[off:off + CHUNK_SIZE]
            digest = hashlib.sha256(chunk).hexdigest()
            cdir = chunks_dir / digest[:2]
            cpath = cdir / digest
            total_chunks += 1
            if cpath.exists():
                dedup_chunks += 1
                dedup_bytes += len(chunk)
            else:
                cdir.mkdir(parents=True, exist_ok=True)
                cpath.write_bytes(chunk)
                new_chunks += 1
            file_chunks.append(digest)
            if len(data) == 0:
                break
            off += CHUNK_SIZE
        total_bytes += len(data)
        manifest_files.append({
            "path": rel_path.replace("\\", "/"),
            "mode": st_mode,
            "size": len(data),
            "chunks": file_chunks,
        })

    manifest_obj = {"v": 1, "files": manifest_files}
    manifest_bytes = json.dumps(manifest_obj, separators=(",", ":")).encode("utf-8")
    if len(manifest_bytes) >= 4096:
        raise RuntimeError(f"LexManifest size {len(manifest_bytes)} >= 4096 byte limit")
    manifest_hash = hashlib.sha256(manifest_bytes).hexdigest()
    (manifests_dir / manifest_hash).write_bytes(manifest_bytes)

    return {
        "manifest_hash": manifest_hash,
        "manifest_bytes": len(manifest_bytes),
        "files": len(manifest_files),
        "total_chunks": total_chunks,
        "new_chunks": new_chunks,
        "dedup_chunks": dedup_chunks,
        "total_bytes": total_bytes,
        "dedup_saved_bytes": dedup_bytes,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="LexCAS binary/rootfs packer")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_pack = sub.add_parser("pack", help="Pack a file or directory into LexCAS")
    p_pack.add_argument("input", type=Path)
    p_pack.add_argument("cas_dir", type=Path)

    p_dedup = sub.add_parser("verify-dedup", help="Pack two inputs and verify chunk deduplication")
    p_dedup.add_argument("input_a", type=Path)
    p_dedup.add_argument("input_b", type=Path)
    p_dedup.add_argument("cas_dir", type=Path)

    args = ap.parse_args()
    if args.cmd == "pack":
        info = pack_path(args.input, args.cas_dir)
        print(json.dumps(info))
        return 0
    if args.cmd == "verify-dedup":
        a = pack_path(args.input_a, args.cas_dir)
        b = pack_path(args.input_b, args.cas_dir)
        if b["dedup_chunks"] < 1:
            print(f"ERROR: expected deduplicated chunks, got {b}", file=sys.stderr)
            return 1
        print(json.dumps({"first": a, "second": b}))
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
