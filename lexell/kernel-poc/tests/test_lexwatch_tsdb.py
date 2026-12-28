#!/usr/bin/env python3
"""Deterministic Multi-Resolution TSDB, Baseline Anomaly & GPU Chart Test Suite for LexWatch.

Proves on a single workstation (no root, no external network):
  1. Multi-resolution rollups (10s raw -> 1m -> 15m) + 24-hour seasonal Welford baseline learning
     with spike-dilution guard.
  2. Accurate NORMAL vs. UNUSUAL anomaly classification (z-score + baseline ratio + SLA breach).
  3. Per-tenant AES-256-GCM encrypted .lwts persistence on disk (wrong-key & wrong-AAD rejection,
     zero plaintext secret/series leaks in raw disk bytes).
  4. Live HTTP workload probe -> POST /watch/ingest/... -> multi-window (15m/1h/24h/7d) GPU
     ```chart``` and ```sparkstrip``` LexDoc output with deploy event pins.
"""

import http.server
import os
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LXLC = os.path.join(ROOT, "lexell", "compiler", "out", "lxlc")
TSDB_LXL = os.path.join(ROOT, "lexell", "kernel-poc", "user", "lexwatch_tsdb.lxl")
LEXWATCH_LXL = os.path.join(ROOT, "lexell", "kernel-poc", "user", "lexwatch.lxl")


def fail(msg: str):
    print(f"FAIL: {msg}", file=sys.stderr)
    sys.exit(1)


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def http_req(port: int, method: str, path: str) -> tuple[int, str]:
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", method=method)
    with urllib.request.urlopen(req, timeout=5) as resp:
        return resp.status, resp.read().decode("utf-8", errors="replace")


def main():
    with tempfile.TemporaryDirectory(prefix="lexwatch_tsdb_") as td:
        # 1. Build & run lexwatch_tsdb native selftest
        tsdb_bin = os.path.join(td, "lexwatch_tsdb")
        cp = subprocess.run([LXLC, "-o", tsdb_bin, TSDB_LXL], capture_output=True, text=True)
        if cp.returncode != 0:
            fail(f"build lexwatch_tsdb failed:\n{cp.stdout}\n{cp.stderr}")
        cp = subprocess.run([tsdb_bin, "--selftest", td], capture_output=True, text=True, timeout=30)
        if cp.returncode != 0 or "PASS lexwatch_tsdb selftest" not in cp.stdout:
            fail(f"lexwatch_tsdb selftest failed:\n{cp.stdout}\n{cp.stderr}")
        print(f"[1/3] {cp.stdout.strip()}")

        # 2. Verify encrypted .lwts file on disk has LWTS v1 header and ZERO plaintext leaks
        lwts_path = os.path.join(td, "metrics.lwts")
        if not os.path.exists(lwts_path):
            fail("metrics.lwts not created on disk")
        raw = open(lwts_path, "rb").read()
        if raw[0:4] != b"LWTS" or struct.unpack_from("<H", raw, 4)[0] != 1:
            fail(f"bad LWTS header: {raw[0:8]!r}")
        for forbidden in (b"checkout", b"deploy v42", b"postgres", b"LWTS-TEXT"):
            if forbidden in raw:
                fail(f"SECURITY VIOLATION: plaintext {forbidden!r} leaked in encrypted .lwts!")
        print(f"[2/3] Verified encrypted .lwts on disk ({len(raw)} bytes, magic=LWTS v1, 0 plaintext leaks)")

        # 3. Live local HTTP workload probe -> POST /watch/ingest -> verify multi-window Trends & GPU charts
        lw_bin = os.path.join(td, "lexwatch")
        cp = subprocess.run([LXLC, "-o", lw_bin, LEXWATCH_LXL], capture_output=True, text=True)
        if cp.returncode != 0:
            fail(f"build lexwatch failed:\n{cp.stdout}\n{cp.stderr}")

        # Start a real local HTTP server to measure actual wall-clock TCP RTT
        app_port = find_free_port()
        class ProbeApp(http.server.BaseHTTPRequestHandler):
            def log_message(self, fmt, *args): pass
            def do_GET(self):
                time.sleep(0.008)  # 8ms real latency to simulate post-deploy slowdown
                self.send_response(200)
                self.end_headers()
                self.wfile.write(b"ok")
        app_srv = http.server.ThreadingHTTPServer(("127.0.0.1", app_port), ProbeApp)
        threading.Thread(target=app_srv.serve_forever, daemon=True).start()

        lw_port = find_free_port()
        proc = subprocess.Popen(
            [lw_bin, "--demo-serve", f"127.0.0.1:{lw_port}"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            ready = ""
            t0 = time.monotonic()
            while time.monotonic() - t0 < 15.0:
                if proc.poll() is not None:
                    break
                line = proc.stderr.readline().strip()
                if line.startswith("READY"):
                    ready = line
                    break
            if not ready:
                fail(f"lexwatch --demo-serve failed:\n{proc.stderr.read()}")

            # Measure real live HTTP RTT against localhost ProbeApp and ingest into LexWatch TSDB
            t_req = time.perf_counter()
            st_app, _ = http_req(app_port, "GET", "/checkout")
            rtt_us = max(100, int((time.perf_counter() - t_req) * 1_000_000))
            if st_app != 200:
                fail("live ProbeApp failed")
            st_in, body_in = http_req(
                lw_port, "POST",
                f"/watch/ingest/acme/payments/checkout?metric=p99_us&unit=us&sla=5000&val={rtt_us}&event=live+probe"
            )
            if st_in != 200 or '"ingested":true' not in body_in:
                fail(f"live ingest failed: {st_in} {body_in}")

            # Verify 15m, 1h, 24h, 7d time windows render valid GPU ```chart``` and ```sparkstrip``` blocks
            for win in ("15m", "1h", "24h", "7d"):
                st, doc = http_req(lw_port, "GET", f"/watch/triage/acme/payments/checkout?view=trends&window={win}")
                if st != 200 or "```sparkstrip" not in doc or "```chart" not in doc or f"({win})" not in doc:
                    fail(f"trends view window={win} missing GPU chart/sparkstrip")
                if "UNUSUAL" not in doc or "NORMAL" not in doc or "baseline_hi:" not in doc:
                    fail(f"trends view window={win} missing baseline/anomaly verdicts")
                if win in ("15m", "1h") and "live probe" not in doc:
                    fail(f"trends view window={win} missing live ingested event marker")

            print(f"[3/3] Live HTTP probe ({rtt_us} us real RTT) ingested & verified across 15m/1h/24h/7d GPU chart views")
        finally:
            app_srv.shutdown()
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()

    print("PASS LexWatch Multi-Resolution TSDB, Baseline & GPU Chart Suite")


if __name__ == "__main__":
    main()
