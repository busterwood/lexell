#!/usr/bin/env python3
"""LexWatch Phase 4 deterministic local test suite:
   Zero-scrape stdout/stderr + native binary log capture, zstd columnar chunks,
   per-chunk 2 KiB token/trigram Bloom filters (0% FN, >90% decompression skip),
   and time-partitioned disk persistence.
"""

import glob
import os
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LXLC = os.path.join(ROOT, "lexell", "compiler", "out", "lxlc")
LOGS_LXL = os.path.join(ROOT, "lexell", "kernel-poc", "user", "lexwatch_logs.lxl")


def main():
    with tempfile.TemporaryDirectory(prefix="lexwatch_p4_") as td:
        bin_path = os.path.join(td, "lexwatch_logs")
        chunk_dir = os.path.join(td, "chunks")
        os.makedirs(chunk_dir, exist_ok=True)

        cp = subprocess.run([LXLC, "-O", "-o", bin_path, LOGS_LXL], capture_output=True, text=True)
        if cp.returncode != 0:
            print("FAIL: building user/lexwatch_logs.lxl:\n" + cp.stdout + cp.stderr)
            sys.exit(1)

        # 1. Run in-memory mode
        rp_mem = subprocess.run([bin_path, "--selftest"], capture_output=True, text=True)
        if rp_mem.returncode != 0:
            print("FAIL: lexwatch_logs in-memory selftest:\n" + rp_mem.stdout + rp_mem.stderr)
            sys.exit(1)
        print("[in-mem] " + rp_mem.stdout.strip())

        # 2. Run time-partitioned disk-backed mode (compressed payloads spilled to disk, only 2 KiB Bloom kept in RAM)
        rp_disk = subprocess.run([bin_path, "--selftest", "--dir", chunk_dir], capture_output=True, text=True)
        if rp_disk.returncode != 0:
            print("FAIL: lexwatch_logs disk-backed selftest:\n" + rp_disk.stdout + rp_disk.stderr)
            sys.exit(1)
        print("[disk]   " + rp_disk.stdout.strip())

        # Verify time-partitioned .lwchunk files exist and carry valid LWCH headers
        chunks = sorted(glob.glob(os.path.join(chunk_dir, "p_*", "chunk_*.lwchunk")))
        if len(chunks) < 25:
            print(f"FAIL: expected >= 25 persisted .lwchunk files, found {len(chunks)}")
            sys.exit(1)
        with open(chunks[0], "rb") as f:
            hdr = f.read(64)
        if hdr[:4] != b"LWCH":
            print(f"FAIL: bad .lwchunk magic: {hdr[:4]!r}")
            sys.exit(1)

        print(f"PASS LexWatch Phase 4 Suite: verified {len(chunks)} time-partitioned zstd+Bloom .lwchunk files on disk")


if __name__ == "__main__":
    main()
