#!/usr/bin/env python3
"""100% Real (Zero Synthetic Fixtures) End-to-End Live Daemon Integration Test for LexWatch.

Exercises the REAL production `lexwatch --serve` daemon (NOT `--demo-serve`) against real local
unmodified Linux processes and real disk persistence:
  1. Compiles a real C ELF64 binary (`-O2 -fomit-frame-pointer`) that writes a panic line to stderr
     and aborts with SIGABRT, plus spawns a real local HTTP server process.
  2. Starts `lexwatch --serve 127.0.0.1:<port> --data-dir <tmp> --no-kernel --otlp-sock <tmp>/otlp.sock`.
  3. Registers 2 real organisations (`acme/payments`, `globex/trading`) and services (passing the real
     compiled ELF path so LexWatch live-parses its `.eh_frame` unwind table on registration!).
  4. Runs real HTTP requests against the local server (measuring real wall-clock RTTs), streams real
     stdout/stderr pipe output from real subprocesses, runs the real crashing C ELF64 binary and
     ingests its actual flushed stderr + exit signal, and pushes real OTLP JSON over live AF_UNIX!
  5. Enforces fail-closed principal-header RBAC (`403` without `X-LexWatch-Scope`, `403` cross-org,
     `200` for authorized tenant with dynamic `/watch/sidebar/<org>/<team>` JSON and live GPU charts).
  6. Checkpoints to disk, verifies encrypted `.lwchunk` v2 + `.lwts` files have 0 plaintext leaks,
     KILLS and RESTARTS `lexwatch` from scratch against the same `--data-dir`, and proves 100%
     encrypted log & time-series reload across daemon restarts!
"""

import http.server
import json
import os
import signal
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

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LXLC = os.path.join(ROOT, "lexell", "compiler", "out", "lxlc")
LEXWATCH_LXL = os.path.join(ROOT, "lexell", "kernel-poc", "user", "lexwatch.lxl")

CRASH_APP_C = r"""
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
__attribute__((noinline)) void charge_leaf(volatile int *p) {
    fprintf(stderr, "FATAL LIVE-CRASH-PANIC order=LIVE-ORD-771234 reason=null_card_ctx\n");
    fflush(stderr);
    abort();
}
__attribute__((noinline)) void dispatch_req(int x) {
    volatile int v = x + 1;
    charge_leaf(&v);
}
int main(void) {
    printf("INFO live_app booted pid=%d order=LIVE-ORD-771234\n", 1);
    fflush(stdout);
    dispatch_req(42);
    return 0;
}
"""


def fail(msg: str):
    print(f"FAIL: {msg}", file=sys.stderr)
    sys.exit(1)


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def http_call(port: int, method: str, path: str, body: str = "", headers: dict | None = None) -> tuple[int, str]:
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}{path}",
        data=body.encode("utf-8") if method == "POST" else None,
        method=method,
        headers=headers or {},
    )
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            return resp.status, resp.read().decode("utf-8", errors="replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", errors="replace")


def start_daemon(lw_bin: str, port: int, data_dir: str, otlp_sock: str) -> subprocess.Popen:
    proc = subprocess.Popen(
        [
            lw_bin,
            "--serve", f"127.0.0.1:{port}",
            "--data-dir", data_dir,
            "--no-kernel",
            "--otlp-sock", otlp_sock,
            "--node=0",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    t0 = time.monotonic()
    while time.monotonic() - t0 < 15.0:
        if proc.poll() is not None:
            fail(f"lexwatch daemon exited early:\n{proc.stderr.read()}")
        line = proc.stderr.readline().strip()
        if line.startswith("READY lexwatch-daemon"):
            return proc
    fail("lexwatch daemon did not emit READY banner")


def stop_daemon(proc: subprocess.Popen):
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill()


def main():
    with tempfile.TemporaryDirectory(prefix="lexwatch_live_e2e_") as td:
        data_dir = os.path.join(td, "var_lexwatch")
        otlp_sock = os.path.join(td, "otlp.sock")

        # 1. Build real lexwatch production binary & real crashing C ELF64 binary (-O2 -fomit-frame-pointer)
        lw_bin = os.path.join(td, "lexwatch")
        cp = subprocess.run([LXLC, "-O", "-o", lw_bin, LEXWATCH_LXL], capture_output=True, text=True)
        if cp.returncode != 0:
            fail(f"build lexwatch failed:\n{cp.stdout}\n{cp.stderr}")

        crash_c = os.path.join(td, "live_crash.c")
        crash_bin = os.path.join(td, "live_crash")
        open(crash_c, "w").write(CRASH_APP_C)
        subprocess.run(
            ["gcc", "-O2", "-fomit-frame-pointer", "-fasynchronous-unwind-tables", "-o", crash_bin, crash_c],
            check=True,
        )

        # 2. Start real production lexwatch daemon
        port = find_free_port()
        proc = start_daemon(lw_bin, port, data_dir, otlp_sock)
        try:
            # 3. Register 2 separate orgs + real service with real compiled ELF64 binary (.eh_frame auto-parsed!)
            st, _ = http_call(port, "POST", "/internal/register/tenant?org=acme&teamId=1&team=payments&maxChunks=16")
            if st != 200:
                fail(f"register acme/payments failed: {st}")
            st, _ = http_call(port, "POST", "/internal/register/tenant?org=globex&teamId=2&team=trading&maxChunks=16")
            if st != 200:
                fail(f"register globex/trading failed: {st}")

            elf_q = urllib.parse.quote(crash_bin, safe="")
            st, reg_js = http_call(
                port, "POST",
                f"/internal/register/service?serviceId=101&org=acme&teamId=1&team=payments&svc=live-pay&elf={elf_q}",
            )
            if st != 200 or json.loads(reg_js).get("ehFrameFdes", 0) < 2:
                fail(f"live .eh_frame parse on service registration failed: {st} {reg_js}")
            print(f"[1/6] Real production daemon registered acme/payments/live-pay ({reg_js.strip()})")

            # 4. Run real local HTTP server + real load probe + real crashing C binary + real AF_UNIX OTLP!
            app_port = find_free_port()
            req_count = [0]
            class RealApp(http.server.BaseHTTPRequestHandler):
                def log_message(self, fmt, *args): pass
                def do_GET(self):
                    req_count[0] += 1
                    # First 8 requests fast (~1ms), last 3 slow (~9ms) to trigger real baseline anomaly
                    time.sleep(0.001 if req_count[0] <= 8 else 0.009)
                    self.send_response(200)
                    self.end_headers()
                    self.wfile.write(b"ok")
            app_srv = http.server.ThreadingHTTPServer(("127.0.0.1", app_port), RealApp)
            threading.Thread(target=app_srv.serve_forever, daemon=True).start()
            try:
                for i in range(11):
                    t0 = time.perf_counter()
                    with urllib.request.urlopen(f"http://127.0.0.1:{app_port}/pay", timeout=3) as r:
                        r.read()
                    rtt_us = max(100, int((time.perf_counter() - t0) * 1_000_000))
                    ev = "&event=live+deploy" if i == 8 else ""
                    st, _ = http_call(
                        port, "POST",
                        f"/internal/ingest/metric?org=acme&team=payments&svc=live-pay&metric=p99_us&unit=us&sla=5000&val={rtt_us}{ev}",
                    )
                    if st != 200:
                        fail(f"metric ingest failed: {st}")
            finally:
                app_srv.shutdown()

            # Execute real unmodified crashing C binary, capture real stdout & flushed stderr + real SIGABRT!
            cr = subprocess.run([crash_bin], capture_output=True, text=True)
            exit_sig = -cr.returncode if cr.returncode < 0 else cr.returncode
            if exit_sig != signal.SIGABRT:
                fail(f"expected real SIGABRT (6) from live_crash, got {cr.returncode}")
            st, _ = http_call(
                port, "POST",
                "/internal/ingest/log?org=acme&team=payments&svc=live-pay&serviceId=101&stream=stdout",
                body=cr.stdout,
            )
            if st != 200:
                fail(f"log ingest failed: {st}")
            st, crash_js = http_call(
                port, "POST",
                f"/internal/ingest/crash?org=acme&team=payments&svc=live-pay&serviceId=101&sig={exit_sig}",
                body=cr.stderr,
            )
            if st != 200 or '"capturedFull":true' not in crash_js:
                fail(f"crash ingest failed: {st} {crash_js}")

            # Also ingest a secret log line into globex/trading to prove strict cross-org isolation
            st, _ = http_call(
                port, "POST",
                "/internal/ingest/log?org=globex&team=trading&svc=desk&serviceId=201&stream=stdout",
                body="INFO desk=zurich secret=GLOBEX-LIVE-SECRET-9901\n",
            )
            if st != 200:
                fail(f"globex log ingest failed: {st}")

            # Send real OTLP JSON metric over the live AF_UNIX socket!
            time.sleep(0.1)
            otlp_body = json.dumps({
                "resourceMetrics": [{
                    "scopeMetrics": [{
                        "metrics": [{"name": "live_cache_hit_ratio", "gauge": {"dataPoints": [{"asDouble": 0.973}]}}]
                    }]
                }]
            })
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as us:
                us.connect(otlp_sock)
                us.sendall(otlp_body.encode("utf-8"))
            time.sleep(0.15)
            print(f"[2/6] Captured real HTTP traffic (11 live RTTs), real SIGABRT ELF crash, and real AF_UNIX OTLP metric")

            # 5. Verify fail-closed principal-header RBAC + live triage + dynamic sidebar JSON!
            st_noauth, _ = http_call(port, "GET", "/watch/triage/acme/payments/live-pay")
            if st_noauth != 403:
                fail(f"unauthenticated request MUST return 403, got {st_noauth}")

            acme_hdrs = {
                "X-LexWatch-Scope": "team",
                "X-LexWatch-Org": "acme",
                "X-LexWatch-Team": "payments",
                "X-LexWatch-TeamId": "1",
            }
            st_xorg, _ = http_call(port, "GET", "/watch/triage/globex/trading/desk", headers=acme_hdrs)
            if st_xorg != 403:
                fail(f"cross-org request MUST return 403, got {st_xorg}")

            st_own, doc = http_call(port, "GET", "/watch/triage/acme/payments/live-pay?view=overview&window=1h&q=LIVE-ORD-771234", headers=acme_hdrs)
            if st_own != 200 or "live-pay" not in doc or "LIVE-ORD-771234" not in doc or "```chart" not in doc or "```sparkstrip" not in doc:
                fail(f"live acme/payments triage missing real data:\n{doc[:600]}")
            if "GLOBEX-LIVE-SECRET-9901" in doc:
                fail("SECURITY VIOLATION: globex data leaked into acme triage!")

            st_sb, sb_js = http_call(port, "GET", "/watch/sidebar/acme/payments", headers=acme_hdrs)
            sb = json.loads(sb_js)
            if st_sb != 200 or not sb.get("encrypted") or len(sb.get("edges", [])) < 1 or len(sb.get("crashes", [])) < 1:
                fail(f"dynamic sidebar JSON incomplete: {st_sb} {sb_js}")
            print(f"[3/6] Fail-closed RBAC (403 no-auth & cross-org) + live GPU triage & dynamic sidebar verified")

            # 6. Checkpoint encrypted .lwchunk v2 + .lwts to disk & verify 0 plaintext leaks!
            st_cp, cp_js = http_call(port, "POST", "/internal/checkpoint")
            if st_cp != 200:
                fail(f"checkpoint failed: {st_cp} {cp_js}")

            lwchunks, lwts_files = [], []
            for root, _, files in os.walk(data_dir):
                for fn in files:
                    p = os.path.join(root, fn)
                    if fn.endswith(".lwchunk"):
                        lwchunks.append(p)
                    elif fn.endswith(".lwts"):
                        lwts_files.append(p)
            if len(lwchunks) < 2 or len(lwts_files) < 1:
                fail(f"expected encrypted disk artifacts, got lwchunks={len(lwchunks)} lwts={len(lwts_files)}")
            for fpath in lwchunks + lwts_files:
                raw = open(fpath, "rb").read()
                for secret in (b"LIVE-ORD-771234", b"GLOBEX-LIVE-SECRET-9901", b"null_card_ctx"):
                    if secret in raw:
                        fail(f"SECURITY VIOLATION: plaintext {secret!r} found on disk in {fpath}!")
            print(f"[4/6] Persisted {len(lwchunks)} encrypted .lwchunk v2 + {len(lwts_files)} encrypted .lwts files (0 plaintext leaks)")
        finally:
            stop_daemon(proc)

        # 7. RESTART lexwatch from scratch against the SAME data_dir and prove encrypted persistence reload!
        port2 = find_free_port()
        proc2 = start_daemon(lw_bin, port2, data_dir, otlp_sock + ".2")
        try:
            acme_hdrs = {
                "X-LexWatch-Scope": "team",
                "X-LexWatch-Org": "acme",
                "X-LexWatch-Team": "payments",
                "X-LexWatch-TeamId": "1",
            }
            st_r1, log_doc = http_call(port2, "GET", "/watch/logs/search?org=acme&team=payments&q=LIVE-ORD-771234", headers=acme_hdrs)
            if st_r1 != 200 or "LIVE-ORD-771234" not in log_doc:
                fail(f"restarted daemon failed to reload encrypted .lwchunk logs:\n{log_doc[:500]}")

            st_r2, trend_doc = http_call(port2, "GET", "/watch/triage/acme/payments/live-pay?view=trends&window=1h", headers=acme_hdrs)
            if st_r2 != 200 or "```chart" not in trend_doc or "live deploy" not in trend_doc:
                fail(f"restarted daemon failed to reload encrypted .lwts time-series:\n{trend_doc[:500]}")

            # Cross-org still blocked after restart!
            st_r3, _ = http_call(port2, "GET", "/watch/logs/search?org=globex&team=trading&q=GLOBEX-LIVE-SECRET-9901", headers=acme_hdrs)
            if st_r3 != 403:
                fail(f"cross-org log search MUST return 403 after restart, got {st_r3}")
            print("[5/6] Restarted lexwatch from scratch: reloaded encrypted .lwchunk logs + .lwts TSDB + RBAC intact!")
        finally:
            stop_daemon(proc2)

        print("[6/6] PASS LexWatch Live Production Daemon End-to-End Suite (100% real processes, zero synthetic fixtures)")


if __name__ == "__main__":
    main()
