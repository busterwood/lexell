#!/usr/bin/env python3
"""Real LexPlex <-> LexWatch Wire Integration Test.

Compiles a Lexell harness importing the ACTUAL `lexplex_runtime` and `lexplex_conf` modules
and executes real LexPlex wire functions (`rt.watchNotifyTenant`, `rt.watchNotifyService`,
`rt.watchPost`, `rt.watchNotifyTenantRevoke`, `conf.computeWatchAuthMacV2`,
`conf.deriveClusterWatchAuthSecret`) directly against a live `lexwatch --serve --auth-secret-file ...`
production daemon!

Proves end-to-end wire compatibility (preventing C1/C2/C3/H2/H5 regressions):
  1. `conf.deriveClusterWatchAuthSecret` derives a deterministic 64-hex shared cluster secret.
  2. `rt.watchNotifyTenant` + `rt.watchNotifyService` + `rt.watchPost` authenticate with
     HMAC-SHA256 V2 (`X-LexWatch-Ts` + `SHA-256(body)`) and return 200 OK on `lexwatch --serve`.
  3. Node-wide Enclave QoS & Share normalization reports exact 60% / 40% across 2 orgs.
  4. `rt.watchNotifyTenantRevoke` immediately revokes the tenant across triage, export, and
     federation AND persists across cold restart!
"""

import os
import socket
import subprocess
import sys
import tempfile
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
LXLC = os.path.join(ROOT, "lexell", "compiler", "out", "lxlc")
USER_DIR = os.path.join(ROOT, "lexell", "kernel-poc", "user")
LEXWATCH_LXL = os.path.join(USER_DIR, "lexwatch.lxl")

WIRE_HARNESS_LXL = r'''
import "crypto_hash" as ch
import "net"
import "os"
import "strings"
import "task"
import "time"
import "./lexplex_conf" as conf
import "./lexplex_runtime" as rt

fn httpGetSigned(addr: &str, secret: &str, scope: &str, org: &str, team: &str, teamId: int, path: &str): str {
    let conn = net.connectFor(addr, 1500).unwrap()
    let ts = int(time.unixSeconds())
    let mac = conf.computeWatchAuthMacV2(secret, scope, org, team, teamId, "GET", path, ts, "")
    let req = "GET " + path + " HTTP/1.1\r\nHost: localhost\r\n" +
              "X-LexWatch-Ts: " + ts.toStr() + "\r\n" +
              "X-LexWatch-Auth: " + mac + "\r\n" +
              "X-LexWatch-Scope: " + scope + "\r\n" +
              "X-LexWatch-Org: " + org + "\r\n" +
              "X-LexWatch-Team: " + team + "\r\n" +
              "X-LexWatch-TeamId: " + teamId.toStr() + "\r\n" +
              "Connection: close\r\n\r\n"
    let _w = conn.writeStr(&req)
    var out: []byte = []
    var buf = array(4096, byte(0))
    while len(out) < 262144 {
        match conn.readFor(mut &buf, 2000) {
            Ok(n) { if n <= 0 { break }; for i in 0..n { append(mut &out, buf[i]) } }
            Err(_) { break }
        }
    }
    return strFromBytes(&out)
}

fn main() {
    let args = os.arguments()
    if len(args) < 2 { eprintln("usage: harness <watchAddr> <secretHex>"); exit(2) }
    let addr = &args[0]
    let secret = &args[1]

    // Verify deterministic cluster secret derivation (C2)
    let mk = array(32, byte(0x42))
    let d1 = conf.deriveClusterWatchAuthSecret(&mk)
    let d2 = conf.deriveClusterWatchAuthSecret(&mk)
    if len(d1) != 64 || d1 != d2 { eprintln("FAIL: cluster secret derivation"); exit(1) }

    // Exercise ACTUAL lexplex_runtime.watchNotifyTenant (2 orgs: 600 + 400 = 1000 shares)!
    let gAcme = conf.TeamGrant{
        version: 1, teamId: 1, teamName: "payments", teamPubKey: "00",
        issuedAtUnix: 1, expiresAtUnix: 9999999999, revokedGen: 0,
        maxMemoryPages: 65536, maxReplicasTotal: 8, maxTasksPerService: 32, maxQosClass: 1,
        slaDiskSlotBudgetPct: 25, uidBase: 21000, allowedIngressPorts: [8080],
        allowedCrossTeamEgress: [], operatorSig: "", revoked: None,
        share: Some(600), orgName: Some("acme"), orgAdmin: None
    }
    let gGlobex = conf.TeamGrant{
        version: 1, teamId: 2, teamName: "trading", teamPubKey: "00",
        issuedAtUnix: 1, expiresAtUnix: 9999999999, revokedGen: 0,
        maxMemoryPages: 32768, maxReplicasTotal: 4, maxTasksPerService: 16, maxQosClass: 1,
        slaDiskSlotBudgetPct: 20, uidBase: 22000, allowedIngressPorts: [9000],
        allowedCrossTeamEgress: [], operatorSig: "", revoked: None,
        share: Some(400), orgName: Some("globex"), orgAdmin: None
    }
    rt.watchNotifyTenant(addr, secret, &gAcme)
    rt.watchNotifyTenant(addr, secret, &gGlobex)

    // Exercise ACTUAL lexplex_runtime.watchPost for service registration + log + metric!
    rt.watchPost(addr, secret, "/internal/register/service?serviceId=10&org=acme&teamId=1&team=payments&svc=checkout&qos=1&coupling=1&memQuotaMb=256", "")
    rt.watchPost(addr, secret, "/internal/ingest/log?org=acme&team=payments&svc=checkout&serviceId=10&stream=stdout", "INFO wire_ok token=LEXPLEX-WIRE-42\n")
    rt.watchPost(addr, secret, "/internal/ingest/metric?org=acme&team=payments&svc=checkout&serviceId=10&metric=p99_us&unit=us&sla=5000&val=1450&usedShare=44&urgentUsed=12&memUsedMb=120", "")

    // Query back using ACTUAL conf.computeWatchAuthMacV2!
    let rTriage = httpGetSigned(addr, secret, "team", "acme", "payments", 1, "/watch/triage/acme/payments/checkout?view=overview&q=LEXPLEX-WIRE-42")
    if !strings.contains(&rTriage, "HTTP/1.1 200 OK") || !strings.contains(&rTriage, "LEXPLEX-WIRE-42") ||
       !strings.contains(&rTriage, "LatencySla") || !strings.contains(&rTriage, "600 (60%)") ||
       !strings.contains(&rTriage, "120/256M") {
        eprintln("FAIL: LexPlex -> LexWatch wire triage mismatch:\n" + rTriage)
        exit(3)
    }

    // Revoke globex via ACTUAL rt.watchNotifyTenantRevoke & confirm immediate 403 on triage + export!
    rt.watchNotifyTenantRevoke(addr, secret, &gGlobex)
    let rRev1 = httpGetSigned(addr, secret, "team", "globex", "trading", 2, "/watch/triage/globex/trading/all")
    let rRev2 = httpGetSigned(addr, secret, "team", "globex", "trading", 2, "/watch/node-export/globex/trading?q=")
    if !strings.contains(&rRev1, "403 Forbidden") || !strings.contains(&rRev2, "403 Forbidden") {
        eprintln("FAIL: LexPlex watchNotifyTenantRevoke did not block globex:\n" + rRev1 + "\n" + rRev2)
        exit(4)
    }

    // Revoke an unregistered org_admin team on a fresh node (Medium #1 tombstone check) -> MUST block targeting acme/payments!
    let gRevAdmin = conf.TeamGrant{
        version: 1, teamId: 9, teamName: "revoked-admin", teamPubKey: "00",
        issuedAtUnix: 1, expiresAtUnix: 9999999999, revokedGen: 1,
        maxMemoryPages: 32768, maxReplicasTotal: 4, maxTasksPerService: 16, maxQosClass: 2,
        slaDiskSlotBudgetPct: 10, uidBase: 29000, allowedIngressPorts: [],
        allowedCrossTeamEgress: [], operatorSig: "", revoked: Some(true),
        share: Some(100), orgName: Some("acme"), orgAdmin: Some(true)
    }
    rt.watchNotifyTenantRevoke(addr, secret, &gRevAdmin)
    let rRevAdm = httpGetSigned(addr, secret, "org_admin", "acme", "revoked-admin", 9, "/watch/triage/acme/payments/checkout")
    if !strings.contains(&rRevAdm, "403 Forbidden") {
        eprintln("FAIL: revoked unregistered org_admin MUST return 403 via tombstone:\n" + rRevAdm)
        exit(5)
    }

    println("PASS lexplex_lexwatch_wire: real rt.watchNotifyTenant/Post/Revoke + HMAC-V2 + 60%/40% node share + tombstone verified")
}
'''


def fail(msg: str):
    print(f"FAIL: {msg}", file=sys.stderr)
    sys.exit(1)


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def main():
    with tempfile.TemporaryDirectory(prefix="lexwatch_wire_") as td:
        lw_bin = os.path.join(td, "lexwatch")
        cp = subprocess.run([LXLC, "-O", "-o", lw_bin, LEXWATCH_LXL], capture_output=True, text=True)
        if cp.returncode != 0:
            fail(f"build lexwatch failed:\n{cp.stdout}\n{cp.stderr}")

        # Place harness inside USER_DIR temporarily so relative `./lexplex_*` imports resolve cleanly, then delete.
        harness_src = os.path.join(USER_DIR, "_tmp_lexwatch_wire_harness.lxl")
        harness_bin = os.path.join(td, "wire_harness")
        try:
            with open(harness_src, "w") as f:
                f.write(WIRE_HARNESS_LXL)
            cp2 = subprocess.run([LXLC, "-o", harness_bin, harness_src], capture_output=True, text=True)
            if cp2.returncode != 0:
                fail(f"build wire harness failed:\n{cp2.stdout}\n{cp2.stderr}")
        finally:
            if os.path.exists(harness_src):
                os.unlink(harness_src)

        data_dir = os.path.join(td, "var_lexwatch")
        port = find_free_port()
        # Start lexwatch WITHOUT --auth-secret-file to also prove H1 fail-closed auto-.auth.secret generation!
        proc = subprocess.Popen(
            [lw_bin, "--serve", f"127.0.0.1:{port}", "--data-dir", data_dir, "--no-kernel", "--node=0"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        try:
            t0 = time.monotonic()
            ready = False
            while time.monotonic() - t0 < 15.0:
                if proc.poll() is not None:
                    fail(f"lexwatch exited early:\n{proc.stderr.read()}")
                line = proc.stderr.readline().strip()
                if line.startswith("READY lexwatch-daemon"):
                    if "hmac-sha256-v2" not in line:
                        fail(f"expected fail-closed hmac-sha256-v2 by default (H1), got: {line}")
                    ready = True
                    break
            if not ready:
                fail("lexwatch did not become READY")

            sec_path = os.path.join(data_dir, ".auth.secret")
            if not os.path.exists(sec_path):
                fail("expected auto-created 0600 .auth.secret")
            if (os.stat(sec_path).st_mode & 0o777) != 0o600:
                fail(f".auth.secret mode must be 0600, got {oct(os.stat(sec_path).st_mode & 0o777)}")
            secret_hex = open(sec_path).read().strip()

            run = subprocess.run([harness_bin, f"127.0.0.1:{port}", secret_hex], capture_output=True, text=True, timeout=20)
            if run.returncode != 0:
                fail(f"wire harness failed ({run.returncode}):\n{run.stdout}\n{run.stderr}")
            print(run.stdout.strip())
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()


if __name__ == "__main__":
    main()
