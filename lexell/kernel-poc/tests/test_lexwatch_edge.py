#!/usr/bin/env python3
"""LexWatch Phase 6 deterministic local test suite:
   1. Real AF_UNIX local socket OTLP JSON metrics/spans ingest -> 64-byte binary LexWatch records
   2. Real local HTTP /metrics Prometheus text scrape -> 64-byte binary LexWatch records
   3. Declarative SLO alert evaluation (new SymptomHash post-deploy, LatencySla breach,
      policy-deny spike, VIP lease loss) -> live outbound JSON webhooks
   4. Encrypted AES-256-GCM periodic cluster heartbeat + isolated DeadManWatcher firing on
      total cluster silence (plus rejecting tampered/replayed packets)
"""

import http.server
import json
import os
import subprocess
import sys
import tempfile
import threading

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LXLC = os.path.join(ROOT, "lexell", "compiler", "out", "lxlc")
EDGE_LXL = os.path.join(ROOT, "lexell", "kernel-poc", "user", "lexwatch_edge.lxl")

PROM_BODY = """# HELP pg_stat_statements_calls_total Total SQL calls
# TYPE pg_stat_statements_calls_total counter
pg_stat_statements_calls_total{db="checkout",op="select"} 1.842e+04
# HELP cache_hit_ratio L1 cache hit ratio
# TYPE cache_hit_ratio gauge
cache_hit_ratio{pool="orders",path="/orders/{id}"} 0.982
business_checkout_usd_total{region="iad"} 45210.75
http_duration_bucket{le="+Inf"} +Inf
gc_pause_seconds{gen="young"} 2.5E-2
"""


def main():
    received_webhooks = []

    class LocalTestHandler(http.server.BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            pass

        def do_GET(self):
            if self.path == "/metrics":
                body = PROM_BODY.encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "text/plain; version=0.0.4")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
            else:
                self.send_response(404)
                self.end_headers()

        def do_POST(self):
            if self.path == "/webhook/alerts":
                length = int(self.headers.get("Content-Length", "0"))
                raw = self.rfile.read(length).decode("utf-8")
                received_webhooks.append(json.loads(raw))
                resp = b'{"ok":true}\n'
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(resp)))
                self.end_headers()
                self.wfile.write(resp)
            else:
                self.send_response(404)
                self.end_headers()

    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), LocalTestHandler)
    port = srv.server_address[1]
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()

    try:
        with tempfile.TemporaryDirectory(prefix="lexwatch_p6_") as td:
            bin_path = os.path.join(td, "lexwatch_edge")
            unix_sock = os.path.join(td, "otlp.sock")

            cp = subprocess.run([LXLC, "-O", "-o", bin_path, EDGE_LXL], capture_output=True, text=True)
            if cp.returncode != 0:
                print("FAIL: building user/lexwatch_edge.lxl:\n" + cp.stdout + cp.stderr)
                sys.exit(1)

            addr = f"127.0.0.1:{port}"
            rp = subprocess.run(
                [bin_path, "--prom", addr, "--webhook", addr, "--unix", unix_sock],
                capture_output=True, text=True, timeout=30
            )
            if rp.returncode != 0:
                print("FAIL: lexwatch_edge selftest:\n" + rp.stdout + rp.stderr)
                sys.exit(1)
            print(rp.stdout.strip())

            got_types = [w["alertType"] for w in received_webhooks]
            expected = [
                "NEW_SYMPTOM_HASH_POST_DEPLOY",
                "LATENCY_SLA_P99_BREACH",
                "POLICY_DENY_SPIKE",
                "VIP_LEASE_LOSS",
                "DEAD_MAN_CLUSTER_HEARTBEAT_LOST",
            ]
            if got_types != expected:
                print(f"FAIL: webhook alert types mismatch!\n  got:      {got_types}\n  expected: {expected}")
                sys.exit(1)
            print(f"PASS LexWatch Phase 6 Suite: verified all {len(received_webhooks)} live JSON webhooks ({', '.join(got_types)})")
    finally:
        srv.shutdown()
        srv.server_close()


if __name__ == "__main__":
    main()
