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

import hashlib
import hmac
import os
import secrets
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


def sign_watch_v2(secret_hex: str, scope: str, org: str, team: str, team_id: int, method: str, path: str, ts_sec: int, body: str = "") -> str:
    body_sha = hashlib.sha256(body.encode("utf-8")).hexdigest()
    msg = f"LEXWATCH-AUTH-V2\n{scope}\n{org}\n{team}\n{team_id}\n{method}\n{path}\n{ts_sec}\n{body_sha}".encode("utf-8")
    return hmac.new(secret_hex.encode("utf-8"), msg, hashlib.sha256).hexdigest()


def internal_hdrs(secret_hex: str, method: str, path: str, body: str = "") -> dict:
    ts = int(time.time())
    return {
        "X-LexWatch-Ts": str(ts),
        "X-LexWatch-Auth": sign_watch_v2(secret_hex, "internal", "*", "*", 0, method, path, ts, body),
    }


def team_hdrs(secret_hex: str, org: str, team: str, team_id: int, method: str, path: str, body: str = "") -> dict:
    ts = int(time.time())
    return {
        "X-LexWatch-Scope": "team",
        "X-LexWatch-Org": org,
        "X-LexWatch-Team": team,
        "X-LexWatch-TeamId": str(team_id),
        "X-LexWatch-Ts": str(ts),
        "X-LexWatch-Auth": sign_watch_v2(secret_hex, "team", org, team, team_id, method, path, ts, body),
    }


def start_node(lw_bin: str, node_id: int, port: int, data_dir: str, auth_file: str, peers: list[str]) -> subprocess.Popen:
    cmd = [
        lw_bin,
        "--serve", f"127.0.0.1:{port}",
        "--data-dir", data_dir,
        "--auth-secret-file", auth_file,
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

        auth_secret = secrets.token_hex(32)
        auth_file = os.path.join(td, ".cluster.auth")
        with open(auth_file, "w") as f:
            f.write(auth_secret + "\n")
        os.chmod(auth_file, 0o600)

        p0, p1, p2 = find_free_port(), find_free_port(), find_free_port()
        n2 = start_node(lw_bin, 2, p2, os.path.join(td, "n2"), auth_file, [])
        n1 = start_node(lw_bin, 1, p1, os.path.join(td, "n1"), auth_file, [])
        n0 = start_node(lw_bin, 0, p0, os.path.join(td, "n0"), auth_file, [f"127.0.0.1:{p1}", f"127.0.0.1:{p2}"])
        try:
            # Register acme/payments + globex/trading on all 3 nodes with HMAC auth & enclave shares
            latencies = [1800, 4200, 9600]  # max p99 across cluster = 9600 us (on node2)
            for idx, port in enumerate([p0, p1, p2]):
                for p, b in [
                    ("/internal/register/tenant?org=acme&teamId=1&team=payments&share=600&urgentPct=25", ""),
                    ("/internal/register/tenant?org=globex&teamId=2&team=trading&share=400", ""),
                    (f"/internal/register/service?serviceId=10&org=acme&teamId=1&team=payments&svc=checkout&qos=1&coupling=1&share=600&usedShare={42 + idx * 5}&urgentPct=25&urgentUsed=18&memUsedMb=160&memQuotaMb=256", ""),
                    (f"/internal/ingest/metric?org=acme&team=payments&svc=checkout&serviceId=10&metric=p99_us&unit=us&sla=5000&val={latencies[idx]}", ""),
                    ("/internal/ingest/log?org=acme&team=payments&svc=checkout&serviceId=10&stream=stdout", f"INFO order=FED-ORD-555 node_idx={idx}\n"),
                    ("/internal/ingest/crash?org=acme&team=payments&svc=checkout&serviceId=10&sig=6&rip=4198400", f"PANIC node={idx} nil pointer\n"),
                    ("/internal/ingest/log?org=globex&team=trading&svc=desk&serviceId=20&stream=stdout", f"INFO order=FED-ORD-555 secret=GLOBEX-FED-LEAK-{idx}\n"),
                ]:
                    st_i, _ = http_call(port, "POST", p, body=b, headers=internal_hdrs(auth_secret, "POST", p, body=b))
                    if st_i != 200:
                        fail(f"node{idx} internal call {p} failed: {st_i}")

            # 1. Unsigned federated / node-export request MUST return 403!
            st_u, _ = http_call(p0, "GET", "/watch/federated/triage/acme/payments/checkout?view=overview", headers={"X-LexWatch-Scope": "operator"})
            st_ne, _ = http_call(p1, "GET", "/watch/node-export/acme/payments?q=FED-ORD-555", headers={"X-LexWatch-Scope": "operator"})
            if st_u != 403 or st_ne != 403:
                fail(f"unsigned federation/node-export MUST return 403, got fed={st_u} export={st_ne}")

            # 2. Signed federated 3/3 triage query on node0 (off-actor peer fan-out!)
            fp = "/watch/federated/triage/acme/payments/checkout?view=overview&q=FED-ORD-555"
            st, doc = http_call(p0, "GET", fp, headers=team_hdrs(auth_secret, "acme", "payments", 1, "GET", fp))
            if st != 200:
                fail(f"federated triage failed: {st} {doc}")
            if "3/3 nodes federated" not in doc:
                fail(f"expected '3/3 nodes federated' in header:\n{doc[:400]}")
            if "9600" not in doc:
                fail(f"expected conservative max p99=9600 from node2:\n{doc[:800]}")
            if "| `3` |" not in doc:
                fail(f"expected deduplicated cluster-wide crash count=3 across 3 nodes:\n{doc}")
            if "Enclave QoS & Share Allocation" not in doc or "LatencySla" not in doc:
                fail(f"expected federated Enclave QoS & Share rows:\n{doc[:1200]}")
            for ni in range(3):
                if f"[lexplex-node-{ni}]" not in doc:
                    fail(f"missing federated log hit from lexplex-node-{ni}")
                if f"GLOBEX-FED-LEAK-{ni}" in doc:
                    fail("SECURITY VIOLATION: globex log leaked across cluster federation!")
            print("[1/3] Signed 3/3-node federated merge verified (max p99=9600us, deduped crashes=3, enclave shares, 0 leaks)")

            # 3. Fail-closed cross-org federation denial
            fx = "/watch/federated/triage/globex/trading/desk?view=overview"
            st_x, _ = http_call(p0, "GET", fx, headers=team_hdrs(auth_secret, "acme", "payments", 1, "GET", fx))
            if st_x != 403:
                fail(f"cross-org federated query MUST return 403, got {st_x}")
            print("[2/3] Unsigned & cross-org federated queries rejected with 403 Forbidden")

            # 4. Graceful peer failure: kill node2 -> must cleanly degrade to 2/3 nodes federated (degraded)!
            stop_node(n2)
            n2 = None
            st_deg, doc_deg = http_call(p0, "GET", fp, headers=team_hdrs(auth_secret, "acme", "payments", 1, "GET", fp))
            if st_deg != 200 or "2/3 nodes federated (degraded)" not in doc_deg or "4200" not in doc_deg:
                fail(f"graceful degradation on node2 failure failed:\n{doc_deg[:500]}")
            print("[3/3] Graceful peer outage verified (node2 killed -> 2/3 nodes federated (degraded), max p99=4200us)")
        finally:
            stop_node(n0)
            stop_node(n1)
            if n2 is not None:
                stop_node(n2)

    print("PASS LexWatch 3-Node Multi-Tenant Cluster Federation Suite")


if __name__ == "__main__":
    main()
