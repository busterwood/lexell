#!/usr/bin/env python3
"""Single-command runnable LexWatch live demo & LexView WebGL2 screenshot generator.

Usage:
  Interactive live demo (opens on http://127.0.0.1:8099/lexwatch.html):
    python3 lexell/kernel-poc/tools/demo_lexwatch.py [--port 8099]

  Capture real 1440x900 LexView WebGL2 screenshots via headless Chromium:
    python3 lexell/kernel-poc/tools/demo_lexwatch.py --screenshots lexell/docs/lexwatch/img
"""

import argparse
import http.server
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LXLC = os.path.join(ROOT, "lexell", "compiler", "out", "lxlc")
LEXWATCH_LXL = os.path.join(ROOT, "lexell", "kernel-poc", "user", "lexwatch.lxl")
LEXVIEW_WEB = os.path.join(ROOT, "lexview", "web")
BUILD_WASM = os.path.join(ROOT, "lexview", "tools", "build_wasm.sh")
LEXVIEW_MAIN = os.path.join(ROOT, "lexview", "engine", "main.lxl")
LEXVIEW_WASM = os.path.join(LEXVIEW_WEB, "lexview.wasm")

FIXTURE_NOFP_C = r"""
#include <stdint.h>
volatile uint64_t g_sink = 0;
__attribute__((noinline)) uint64_t leaf_work(uint64_t x) {
    volatile uint64_t buf[6]; buf[0] = x * 3 + 7; buf[5] = buf[0] ^ 0x55aa; g_sink += buf[5]; return buf[5];
}
__attribute__((noinline)) uint64_t mid_dispatch(uint64_t x) {
    volatile uint64_t tmp[4]; tmp[0] = x + 11; return leaf_work(tmp[0]) + tmp[0];
}
__attribute__((noinline)) uint64_t top_handler(uint64_t x) {
    volatile uint64_t acc = x; return mid_dispatch(acc + 1) + acc;
}
int main(void) { return (int)(top_handler(42) & 0xff); }
"""


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def ensure_builds(work_dir: str):
    if not os.path.exists(LEXVIEW_WASM):
        print("[demo] Building lexview.wasm via lexview/tools/build_wasm.sh ...")
        subprocess.run([BUILD_WASM, LEXVIEW_MAIN, "-o", LEXVIEW_WASM], check=True)

    nofp_c = os.path.join(work_dir, "checkout_nofp.c")
    nofp_bin = os.path.join(work_dir, "checkout_nofp")
    with open(nofp_c, "w") as f:
        f.write(FIXTURE_NOFP_C)
    subprocess.run(
        ["gcc", "-O2", "-fomit-frame-pointer", "-fasynchronous-unwind-tables", "-o", nofp_bin, nofp_c],
        check=True,
    )

    lw_bin = os.path.join(work_dir, "lexwatch")
    print("[demo] Building native lexwatch collector ...")
    subprocess.run([LXLC, "-O", "-o", lw_bin, LEXWATCH_LXL], check=True)
    return lw_bin, nofp_bin


def make_proxy_handler(backend_port: int):
    class ProxyAndStaticHandler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *args, **kwargs):
            super().__init__(*args, directory=LEXVIEW_WEB, **kwargs)

        def log_message(self, fmt, *args):
            pass

        def _proxy(self, method: str):
            url = f"http://127.0.0.1:{backend_port}{self.path}"
            req = urllib.request.Request(url, method=method)
            try:
                with urllib.request.urlopen(req, timeout=5) as resp:
                    body = resp.read()
                    self.send_response(resp.status)
                    self.send_header("Content-Type", resp.headers.get("Content-Type", "text/plain"))
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
            except Exception as e:
                msg = f"backend error: {e}\n".encode("utf-8")
                self.send_response(502)
                self.send_header("Content-Length", str(len(msg)))
                self.end_headers()
                self.wfile.write(msg)

        def do_GET(self):
            if self.path == "/" or self.path == "":
                self.send_response(302)
                self.send_header("Location", "/lexwatch.html")
                self.end_headers()
                return
            if self.path.startswith("/watch/"):
                self._proxy("GET")
                return
            super().do_GET()

        def do_POST(self):
            if self.path.startswith("/ffdc/") or self.path.startswith("/watch/ingest/"):
                self._proxy("POST")
                return
            self.send_response(404)
            self.end_headers()

    return ProxyAndStaticHandler


def capture_screenshots(port: int, out_dir: str):
    chromium = shutil.which("chromium") or shutil.which("google-chrome")
    if not chromium:
        print("FAIL: chromium/google-chrome not found for screenshot capture", file=sys.stderr)
        sys.exit(1)
    os.makedirs(out_dir, exist_ok=True)

    shots = [
        ("01-triage-overview.png", f"http://127.0.0.1:{port}/lexwatch.html?tenant=acme/payments&service=checkout&view=overview&window=1h&theme=slate"),
        ("02-bloom-log-search.png", f"http://127.0.0.1:{port}/lexwatch.html?tenant=acme/payments&service=checkout&view=logs&window=1h&q=10.198.42.207&theme=slate"),
        ("03-ffdc-crash-inbox.png", f"http://127.0.0.1:{port}/lexwatch.html?tenant=acme/payments&service=checkout&view=crash&window=1h&theme=slate"),
        ("04-cpu-flamegraph.png", f"http://127.0.0.1:{port}/lexwatch.html?tenant=acme/payments&service=checkout&view=profile&window=1h&theme=slate"),
        ("05-slo-deadman-alerts.png", f"http://127.0.0.1:{port}/lexwatch.html?tenant=acme/payments&service=checkout&view=alerts&window=1h&theme=nordic"),
        ("06-multitenant-isolation.png", f"http://127.0.0.1:{port}/lexwatch.html?tenant=globex/trading&service=match-engine&view=overview&window=1h&theme=obsidian"),
        ("07-trends-baselines.png", f"http://127.0.0.1:{port}/lexwatch.html?tenant=acme/payments&service=checkout&view=trends&window=1h&theme=slate"),
        ("08-enclave-qos-shares.png", f"http://127.0.0.1:{port}/lexwatch.html?tenant=acme/payments&service=checkout&view=enclaves&window=1h&theme=slate"),
    ]
    for fname, url in shots:
        dst = os.path.join(out_dir, fname)
        cmd = [
            chromium,
            "--headless=new",
            "--no-sandbox",
            "--disable-dev-shm-usage",
            "--use-gl=angle",
            "--use-angle=swiftshader",
            "--enable-webgl",
            "--enable-unsafe-swiftshader",
            "--window-size=1440,900",
            "--virtual-time-budget=4000",
            f"--screenshot={dst}",
            url,
        ]
        cp = subprocess.run(cmd, capture_output=True, text=True, timeout=45)
        if cp.returncode != 0 or not os.path.exists(dst) or os.path.getsize(dst) < 5000:
            print(f"FAIL: screenshot {fname} failed:\n{cp.stderr}", file=sys.stderr)
            sys.exit(1)
        print(f"Captured {dst} ({os.path.getsize(dst):,} bytes)")


def main():
    ap = argparse.ArgumentParser(description="Run live LexWatch + LexView WebGL2 demo server")
    ap.add_argument("--port", type=int, default=8099, help="HTTP port for LexView + LexWatch UI")
    ap.add_argument("--screenshots", type=str, default="", help="Capture 5 real PNG screenshots into this directory and exit")
    args = ap.parse_args()

    with tempfile.TemporaryDirectory(prefix="lexwatch_demo_") as td:
        lw_bin, nofp_bin = ensure_builds(td)
        backend_port = find_free_port()
        backend_addr = f"127.0.0.1:{backend_port}"

        proc = subprocess.Popen(
            [lw_bin, "--demo-serve", backend_addr, "--elf", nofp_bin],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            # Wait for READY banner on unbuffered stderr (with process exit check).
            ready = ""
            t0 = time.monotonic()
            while time.monotonic() - t0 < 20.0:
                if proc.poll() is not None:
                    break
                line = proc.stderr.readline().strip()
                if line.startswith("READY"):
                    ready = line
                    break
            if not ready:
                err = proc.stderr.read()
                print(f"FAIL: lexwatch backend did not become ready:\n{err}", file=sys.stderr)
                sys.exit(1)
            print(f"[demo] {ready}", flush=True)

            # Run a real local HTTP probe to measure live wall-clock RTT and ingest into LexWatch TSDB
            probe_port = find_free_port()
            class LocalProbeApp(http.server.BaseHTTPRequestHandler):
                def log_message(self, fmt, *args): pass
                def do_GET(self):
                    time.sleep(0.0082)  # 8.2 ms live post-deploy regression
                    self.send_response(200)
                    self.end_headers()
                    self.wfile.write(b"ok")
            probe_srv = http.server.ThreadingHTTPServer(("127.0.0.1", probe_port), LocalProbeApp)
            threading.Thread(target=probe_srv.serve_forever, daemon=True).start()
            try:
                t_p = time.perf_counter()
                with urllib.request.urlopen(f"http://127.0.0.1:{probe_port}/checkout", timeout=3) as pr:
                    pr.read()
                live_us = max(100, int((time.perf_counter() - t_p) * 1_000_000))
                req_in = urllib.request.Request(
                    f"http://127.0.0.1:{backend_port}/watch/ingest/acme/payments/checkout?metric=p99_us&unit=us&sla=5000&val={live_us}",
                    method="POST",
                )
                with urllib.request.urlopen(req_in, timeout=3) as ir:
                    ir.read()
                print(f"[demo] Live local HTTP probe measured real RTT = {live_us} us -> ingested into TSDB", flush=True)
            finally:
                probe_srv.shutdown()

            web_port = find_free_port() if args.screenshots else args.port
            srv = http.server.ThreadingHTTPServer(("127.0.0.1", web_port), make_proxy_handler(backend_port))
            t = threading.Thread(target=srv.serve_forever, daemon=True)
            t.start()
            try:
                if args.screenshots:
                    capture_screenshots(web_port, args.screenshots)
                else:
                    print(f"[demo] LexWatch Live Triage UI: http://127.0.0.1:{web_port}/lexwatch.html")
                    print("[demo] Press Ctrl+C to stop.")
                    while True:
                        time.sleep(1)
            finally:
                srv.shutdown()
                srv.server_close()
        except KeyboardInterrupt:
            print("\n[demo] Stopping LexWatch demo server.")
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.kill()


if __name__ == "__main__":
    main()
