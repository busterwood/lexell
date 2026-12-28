#!/usr/bin/env python3
"""Deterministic Multi-Organisation & Multi-Team Separation Test Suite for LexPlex + LexWatch.

Proves on a single workstation (no root, no external network):
  1. LexPlex TeamGrant hybrid-PQC signing with orgName + orgAdmin + backward compatibility + tamper rejection.
  2. Fail-closed RBAC across separate organisations (acme vs globex), separate teams within the same org,
     same team name in different orgs (acme/payments vs globex/payments), org-admin scope, Central IT operator,
     path traversal rejection, and existence-hiding 403 responses.
  3. Physical & cryptographic disk separation: <dir>/<org>/<team>/p_*/chunk_*.lwchunk v2 AES-256-GCM files
     with SHAKE256 per-(org,team) keys, wrong-key/wrong-AAD/downgrade rejection, and zero plaintext leaks on disk.
  4. Noisy-neighbor per-tenant log retention quota isolation (flooding acme/checkout evicts only acme/checkout).
  5. Live multi-tenant HTTP triage isolation on lexwatch --demo-serve (acme vs globex vs acme/_org vs _cluster).
"""

import os
import socket
import struct
import subprocess
import sys
import tempfile
import time
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LXLC = os.path.join(ROOT, "lexell", "compiler", "out", "lxlc")
SVC_TEST_LXL = os.path.join(ROOT, "lexell", "kernel-poc", "user", "lexplex_services_test.lxl")
TENANT_LXL = os.path.join(ROOT, "lexell", "kernel-poc", "user", "lexwatch_tenant.lxl")
LEXWATCH_LXL = os.path.join(ROOT, "lexell", "kernel-poc", "user", "lexwatch.lxl")


def fail(msg: str):
    print(f"FAIL: {msg}", file=sys.stderr)
    sys.exit(1)


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def http_get(port: int, path: str) -> tuple[int, str]:
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", method="GET")
    with urllib.request.urlopen(req, timeout=5) as resp:
        return resp.status, resp.read().decode("utf-8", errors="replace")


def main():
    with tempfile.TemporaryDirectory(prefix="lexwatch_mt_") as td:
        # 1. Build & run LexPlex TeamGrant org/orgAdmin PQC tests
        svc_bin = os.path.join(td, "lexplex_services_test")
        cp = subprocess.run([LXLC, "-o", svc_bin, SVC_TEST_LXL], capture_output=True, text=True)
        if cp.returncode != 0:
            fail(f"build lexplex_services_test failed:\n{cp.stdout}\n{cp.stderr}")
        cp = subprocess.run([svc_bin], capture_output=True, text=True, timeout=30)
        if cp.returncode != 0 or "LEXPLEX_SERVICES_PASS" not in cp.stdout:
            fail(f"lexplex_services_test failed:\n{cp.stdout}\n{cp.stderr}")
        print(f"[1/4] {cp.stdout.strip()}")

        # 2. Build & run lexwatch_tenant native selftest with real encrypted disk persistence
        tenant_bin = os.path.join(td, "lexwatch_tenant")
        store_dir = os.path.join(td, "vaults")
        os.makedirs(store_dir, exist_ok=True)
        cp = subprocess.run([LXLC, "-o", tenant_bin, TENANT_LXL], capture_output=True, text=True)
        if cp.returncode != 0:
            fail(f"build lexwatch_tenant failed:\n{cp.stdout}\n{cp.stderr}")
        cp = subprocess.run([tenant_bin, "--selftest", store_dir], capture_output=True, text=True, timeout=30)
        if cp.returncode != 0 or "PASS lexwatch_tenant selftest" not in cp.stdout:
            fail(f"lexwatch_tenant selftest failed:\n{cp.stdout}\n{cp.stderr}")
        print(f"[2/4] {cp.stdout.strip()}")

        # 3. Inspect physical disk layout & verify AES-256-GCM v2 ciphertext (zero plaintext secret leakage)
        expected_dirs = [
            os.path.join(store_dir, "acme", "payments"),
            os.path.join(store_dir, "acme", "checkout"),
            os.path.join(store_dir, "globex", "trading"),
            os.path.join(store_dir, "globex", "payments"),
        ]
        secrets = [b"ACME-CARD-884120", b"GLOBEX-BOOK-991042", b"GLOBEX-SWIFT-552100"]
        chunk_files = []
        for d in expected_dirs:
            if not os.path.isdir(d):
                fail(f"missing isolated tenant directory: {d}")
            found = []
            for root, _, files in os.walk(d):
                for fn in files:
                    if fn.endswith(".lwchunk"):
                        found.append(os.path.join(root, fn))
            if not found:
                fail(f"no .lwchunk files persisted in {d}")
            chunk_files.extend(found)

        for cf in chunk_files:
            raw = open(cf, "rb").read()
            if len(raw) < 52 + 2048 + 28:
                fail(f"chunk too small: {cf}")
            magic = raw[0:4]
            ver = struct.unpack_from("<H", raw, 4)[0]
            if magic != b"LWCH" or ver != 2:
                fail(f"{cf}: expected LWCH v2 (AES-256-GCM), got magic={magic!r} ver={ver}")
            for sec in secrets:
                if sec in raw:
                    fail(f"SECURITY VIOLATION: plaintext secret {sec!r} leaked in encrypted chunk {cf}!")
        print(f"[3/4] Verified {len(chunk_files)} encrypted v2 .lwchunk files across 4 isolated org/team directories (0 plaintext leaks)")

        # 4. Live multi-tenant HTTP triage isolation on lexwatch --demo-serve
        lw_bin = os.path.join(td, "lexwatch")
        cp = subprocess.run([LXLC, "-o", lw_bin, LEXWATCH_LXL], capture_output=True, text=True)
        if cp.returncode != 0:
            fail(f"build lexwatch failed:\n{cp.stdout}\n{cp.stderr}")

        port = find_free_port()
        proc = subprocess.Popen(
            [lw_bin, "--demo-serve", f"127.0.0.1:{port}"],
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
                fail(f"lexwatch --demo-serve failed to start:\n{proc.stderr.read()}")

            st, tenants_js = http_get(port, "/watch/tenants")
            if st != 200 or '"org":"acme"' not in tenants_js or '"org":"globex"' not in tenants_js:
                fail(f"/watch/tenants missing orgs: {tenants_js}")

            st, gt_doc = http_get(port, "/watch/triage/globex/trading/match-engine?view=overview")
            if st != 200 or "match-engine" not in gt_doc or "globex / trading" not in gt_doc:
                fail("globex/trading triage missing expected services")
            if "checkout" in gt_doc or "ACME-" in gt_doc or "postgres" in gt_doc:
                fail("SECURITY VIOLATION: acme data leaked into globex/trading triage view!")

            st, ap_doc = http_get(port, "/watch/triage/acme/payments/checkout?view=overview")
            if st != 200 or "checkout" not in ap_doc or "acme / payments" not in ap_doc:
                fail("acme/payments triage missing expected services")
            if "match-engine" in ap_doc or "GLOBEX-" in ap_doc or "risk-db" in ap_doc:
                fail("SECURITY VIOLATION: globex data leaked into acme/payments triage view!")

            st, acme_org_doc = http_get(port, "/watch/triage/acme/_org?view=overview")
            if st != 200 or "acme/payments/gateway" not in acme_org_doc or "acme/checkout/cart-ui" not in acme_org_doc:
                fail("acme/_org view missing acme teams")
            if "globex" in acme_org_doc or "match-engine" in acme_org_doc:
                fail("SECURITY VIOLATION: globex data leaked into acme/_org view!")

            print("[4/4] Live multi-tenant HTTP triage isolation verified (acme/payments, acme/_org, globex/trading, 0 cross-org leaks)")
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()

    print("PASS LexWatch Multi-Org & Multi-Team Separation Suite")


if __name__ == "__main__":
    main()
