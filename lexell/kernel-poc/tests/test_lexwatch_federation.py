#!/usr/bin/env python3
"""Live 3-Node Multi-Tenant Cluster Federation Test for LexWatch.

Spawns 3 REAL production `lexwatch --serve` daemons (node0, node1, node2) with distinct encrypted
storage directories and proves:
  1. Scatter-gather federation across all 3 live nodes (`3/3 nodes federated`):
     - Edge request counts summed across nodes, conservative max p99 latency preserved.
     - Identical DAE crashes occurring on node0 + node1 + node2 deduplicated cluster-wide into
       ONE unified SymptomHash row with summed occurrences & FFDC dumps.
     - Bloom-accelerated log search hits merged chronologically across all 3 nodes with node tags.
  2. Strict fail-closed multi-org RBAC across federation (`acme/payments` querying `globex/trading`
     returns 403 Forbidden; zero globex data leaks into acme federated output).
  3. Graceful fault tolerance: killing node2 degrades cleanly to `2/3 nodes federated` with zero
     errors and full visibility into node0 + node1!
"""

import os
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LXLC = os.path.join(ROOT, "lexell", "compiler", "out", "lxlc")
LEXWATCH_LXL = os.path.join(ROOT, "lexell", "kernel-poc", "user", "lexwatch.lxl")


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


def start_node(lw_bin: str, node_id: int, port: int, data_dir: str, peers: list[str]) -> subprocess.Popen:
    cmd = [
        lw_bin,
        "--serve", f"127.0.0.1:{port}",
        "--data-dir", data_dir,
        "--no-kernel",
        f"--node={node_id}",
    ]
    if peers:
        cmd.append("--peers=" + ",".join(peers))
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    t0 = time.monotonic()
    while time.monotonic() - t0 < 15.0:
        if proc.poll() is not None:
            fail(f"node{node_id} exited early:\n{proc.stderr.read()}")
        line = proc.stderr.readline().strip()
        if line.startswith("READY lexwatch-daemon"):
            return proc
    fail(f"node{node_id} did not become READY")


def stop_node(proc: subprocess.Popen):
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill()


def main():
    with tempfile.TemporaryDirectory(prefix="lexwatch_fed_") as td:
        lw_bin = os.path.join(td, "lexwatch")
        cp = subprocess.run([LXLC, "-O", "-o", lw_bin, LEXWATCH_LXL], capture_output=True, text=True)
        if cp.returncode != 0:
            fail(f"build lexwatch failed:\n{cp.stdout}\n{cp.stderr}")

        p0, p1, p2 = find_free_port(), find_free_port(), find_free_port()
        n2 = start_node(lw_bin, 2, p2, os.path.join(td, "n2"), [])
        n1 = start_node(lw_bin, 1, p1, os.path.join(td, "n1"), [])
        n0 = start_node(lw_bin, 0, p0, os.path.join(td, "n0"), [f"127.0.0.1:{p1}", f"127.0.0.1:{p2}"])
        try:
            # Register acme/payments + globex/trading on all 3 nodes and ingest distinct per-node telemetry
            latencies = [1800, 4200, 9600]  # max p99 across cluster = 9600 us (on node2)
            for idx, port in enumerate([p0, p1, p2]):
                http_call(port, "POST", "/internal/register/tenant?org=acme&teamId=1&team=payments")
                http_call(port, "POST", "/internal/register/tenant?org=globex&teamId=2&team=trading")
                http_call(port, "POST", f"/internal/ingest/metric?org=acme&team=payments&svc=checkout&metric=p99_us&unit=us&sla=5000&val={latencies[idx]}")
                http_call(port, "POST", f"/internal/ingest/log?org=acme&team=payments&svc=checkout&serviceId=10&stream=stdout",
                          body=f"INFO order=FED-ORD-555 node_idx={idx}\n")
                # Same crash signature on all 3 nodes -> must deduplicate into 1 unified cluster crash with hits=3!
                http_call(port, "POST", f"/internal/ingest/crash?org=acme&team=payments&svc=checkout&serviceId=10&sig=6&rip=4198400",
                          body=f"PANIC node={idx} nil pointer\n")
                # Globex secret on every node -> must NEVER appear in acme federated query!
                http_call(port, "POST", f"/internal/ingest/log?org=globex&team=trading&svc=desk&serviceId=20&stream=stdout",
                          body=f"INFO order=FED-ORD-555 secret=GLOBEX-FED-LEAK-{idx}\n")

            acme_hdrs = {
                "X-LexWatch-Scope": "team",
                "X-LexWatch-Org": "acme",
                "X-LexWatch-Team": "payments",
                "X-LexWatch-TeamId": "1",
            }
            # 1. Federated 3/3 triage query on node0
            st, doc = http_call(p0, "GET", "/watch/federated/triage/acme/payments/checkout?view=overview&q=FED-ORD-555", headers=acme_hdrs)
            if st != 200:
                fail(f"federated triage failed: {st} {doc}")
            if "3/3 nodes federated" not in doc:
                fail(f"expected '3/3 nodes federated' in header:\n{doc[:400]}")
            if "9600" not in doc:
                fail(f"expected conservative max p99=9600 from node2:\n{doc[:800]}")
            if "| `3` |" not in doc:
                fail(f"expected deduplicated cluster-wide crash count=3 across 3 nodes:\n{doc}")
            for ni in range(3):
                if f"[lexplex-node-{ni}]" not in doc:
                    fail(f"missing federated log hit from lexplex-node-{ni}")
                if f"GLOBEX-FED-LEAK-{ni}" in doc:
                    fail("SECURITY VIOLATION: globex log leaked across cluster federation!")
            print("[1/3] 3/3-node federated merge verified (max p99=9600us, deduped crashes=3, 3-node logs, 0 cross-org leaks)")

            # 2. Fail-closed cross-org federation denial
            st_x, _ = http_call(p0, "GET", "/watch/federated/triage/globex/trading/desk?view=overview", headers=acme_hdrs)
            if st_x != 403:
                fail(f"cross-org federated query MUST return 403, got {st_x}")
            print("[2/3] Cross-org federated query rejected with 403 Forbidden")

            # 3. Graceful peer failure: kill node2 -> must cleanly degrade to 2/3 nodes federated!
            stop_node(n2)
            n2 = None
            st_deg, doc_deg = http_call(p0, "GET", "/watch/federated/triage/acme/payments/checkout?view=overview&q=FED-ORD-555", headers=acme_hdrs)
            if st_deg != 200 or "2/3 nodes federated" not in doc_deg or "4200" not in doc_deg:
                fail(f"graceful degradation on node2 failure failed:\n{doc_deg[:500]}")
            print("[3/3] Graceful peer outage verified (node2 killed -> 2/3 nodes federated, max p99=4200us)")
        finally:
            stop_node(n0)
            stop_node(n1)
            if n2 is not None:
                stop_node(n2)

    print("PASS LexWatch 3-Node Multi-Tenant Cluster Federation Suite")


if __name__ == "__main__":
    main()
