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
MANIFEST_MAX_BYTES = 2097152


def pack_path(input_path: Path, out_cas_dir: Path, entry: str | None = None, hash_alg: str = "sha256") -> dict:
    if hash_alg not in ("sha256", "sha384"):
        raise ValueError(f"Unsupported hash_alg: {hash_alg}")
    def digest_hex(b: bytes) -> str:
        return hashlib.sha384(b).hexdigest() if hash_alg == "sha384" else hashlib.sha256(b).hexdigest()

    chunks_dir = out_cas_dir / "chunks"
    manifests_dir = out_cas_dir / "manifests"
    chunks_dir.mkdir(parents=True, exist_ok=True)
    manifests_dir.mkdir(parents=True, exist_ok=True)

    is_dir = input_path.is_dir()
    if input_path.is_file():
        entries = [("file", input_path.name, input_path)]
    elif is_dir:
        entries = []
        for p in sorted(input_path.rglob("*")):
            rel = str(p.relative_to(input_path)).replace("\\", "/")
            if p.is_symlink():
                entries.append(("link", rel, p))
            elif p.is_file():
                entries.append(("file", rel, p))
    else:
        raise FileNotFoundError(f"Input path not found: {input_path}")

    manifest_files = []
    total_chunks = 0
    new_chunks = 0
    dedup_chunks = 0
    total_bytes = 0
    dedup_bytes = 0
    symlinks = 0
    use_multi_schema = is_dir or entry is not None

    for kind, rel_path, fpath in entries:
        if kind == "link":
            target = os.readlink(fpath)
            manifest_files.append({
                "path": rel_path,
                "mode": 0o777,
                "size": 0,
                "link": target,
                "chunks": [],
            })
            symlinks += 1
            continue

        data = fpath.read_bytes()
        st_mode = os.lstat(fpath).st_mode & 0o777
        if input_path.is_file() and (st_mode & 0o111) == 0:
            st_mode = 0o755
        file_chunks = []
        off = 0
        while off < len(data) or (len(data) == 0 and off == 0):
            chunk = data[off:off + CHUNK_SIZE]
            digest = digest_hex(chunk)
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
        entry_obj: dict = {
            "path": rel_path,
            "mode": st_mode,
            "size": len(data),
        }
        if use_multi_schema:
            entry_obj["fhash"] = digest_hex(data)
        entry_obj["chunks"] = file_chunks
        manifest_files.append(entry_obj)

    if use_multi_schema:
        eff_entry = entry if entry is not None else ("/bin/app" if is_dir else input_path.name)
        manifest_obj: dict = {"v": 1, "entry": eff_entry, "files": manifest_files}
    else:
        manifest_obj = {"v": 1, "files": manifest_files}
    if hash_alg == "sha384":
        manifest_obj["hash_alg"] = "sha384"
    manifest_bytes = json.dumps(manifest_obj, separators=(",", ":")).encode("utf-8")
    if len(manifest_bytes) >= MANIFEST_MAX_BYTES:
        raise RuntimeError(f"LexManifest size {len(manifest_bytes)} >= {MANIFEST_MAX_BYTES} byte limit")
    manifest_hash = digest_hex(manifest_bytes)
    (manifests_dir / manifest_hash).write_bytes(manifest_bytes)

    return {
        "manifest_hash": manifest_hash,
        "manifest_bytes": len(manifest_bytes),
        "files": len(manifest_files),
        "symlinks": symlinks,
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
    p_pack.add_argument("--entry", default=None, help="Container entrypoint path (default /bin/app for dirs)")
    p_pack.add_argument("--hash-alg", default="sha256", choices=["sha256", "sha384"])

    p_dedup = sub.add_parser("verify-dedup", help="Pack two inputs and verify chunk deduplication")
    p_dedup.add_argument("input_a", type=Path)
    p_dedup.add_argument("input_b", type=Path)
    p_dedup.add_argument("cas_dir", type=Path)

    args = ap.parse_args()
    if args.cmd == "pack":
        info = pack_path(args.input, args.cas_dir, entry=args.entry, hash_alg=args.hash_alg)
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
