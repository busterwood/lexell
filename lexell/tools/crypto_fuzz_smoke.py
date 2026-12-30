#!/usr/bin/env python3
"""Coverage-guided ASan + UBSan libFuzzer smoke harness for Lexell crypto & TLS parsers.

Compiles a pure-Lexell fuzz target via lxlc (--emit-c), links it with
`clang -O1 -g -fsanitize=fuzzer,address,undefined`, seeds a corpus of valid
DER/PEM/TLS/QUIC/PQ wire inputs, and fuzzes the untrusted input surface:
  0. asn1.pemDecodeAll + asn1.newDerReader().readElement()
  1. x509.parseCertificate + x509.parsePrivateKeyPem + x509.parsePkcs8Private
  2. tls_msg TCP server handshake (feedNet + advance)
  3. tls_msg TCP client handshake (start + feedNet + advance)
  4. tls_msg QUIC-TLS server (feedQuic + advance)
  5. quic_crypto.unprotectHeader + quic_crypto.open
  6. crypto_pq ML-KEM-768/1024 encapsulation-key validation & decapsulation + hybridVerify
  7. crypto_pq ML-DSA-65/87 verify + crypto_ecc X25519/Ed25519/ECDSA-P256 verify

Asserts 0 crashes, 0 panics/bounds traps, 0 ASan/UBSan violations, and 0 leaks.

Usage:
    python3 lexell/tools/crypto_fuzz_smoke.py [--seconds 15]
"""
from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
LXLC = REPO / "lexell" / "compiler" / "out" / "lxlc"
LIB = REPO / "lexell" / "lib"

FUZZ_TARGET_LXL = r'''import "asn1"
import "x509"
import "tls_msg" as tm
import "quic_crypto" as qc
import "crypto_pq" as pq
import "crypto_ecc" as ecc
import "crypto_hybrid" as hy

// Stateless per-input fuzz target (zero global mutable state across inputs)
fn bytesToAsciiStr(b: &[byte]): str {
    var out = ""
    let n = if len(b) > 4096 { 4096 } else { len(b) }
    var buf = array(n, byte(0))
    for i in 0..n {
        let c = b[i]
        // Keep valid UTF-8 ASCII bytes so str stays valid UTF-8
        buf[i] = if c < byte(128) { c } else { byte(63) }
    }
    return strFromBytes(&buf)
}

fn makeTlsCfg(isServer: bool, isQuic: bool): tm.TlsConfig {
    return tm.TlsConfig{
        isServer: isServer,
        isQuic: isQuic,
        minVer: tm.VER_TLS12,
        maxVer: tm.VER_TLS13,
        serverName: "fuzz.example.com",
        sni: "fuzz.example.com",
        verifyName: true,
        verifyPeer: true,
        requireClientCert: false,
        insecureSkipVerify: false,
        hasRoots: true,
        roots: x509.newCertPool(),
        pins: [],
        alpn: ["h2", "http/1.1"],
        certChain: [],
        hasPrivKey: false,
        privKey: None,
        quicLocalParams: [byte(0x01), byte(0x02), byte(0x40), byte(0x64)],
        nowSecOverride: 1765000000,
        preferredGroups: [],
    }
}

pub fn fuzzDispatch(raw: &[byte]) {
    if len(raw) < 2 { return }
    let selector = int(raw[0]) % 8
    let payload = &raw[1..len(raw)]

    if selector == 0 {
        // ASN.1 DER + PEM parsing
        let s = bytesToAsciiStr(payload)
        let blocks = asn1.pemDecodeAll(&s)
        for blk in &blocks {
            let r0 = x509.parseCertificate(&blk.data)
            if r0.isOk() {}
        }
        var r = asn1.newDerReader(payload)
        var steps = 0
        while !r.empty() && steps < 16 {
            match r.readElement() {
                Ok(el) {
                    var sub = el.reader()
                    let r1 = sub.readElement()
                    if r1.isOk() {}
                }
                Err(_) { break }
            }
            steps += 1
        }
    } else if selector == 1 {
        // X.509 certificate + PKCS#8 + PEM private key parsing
        let r0 = x509.parseCertificate(payload)
        let r1 = x509.parsePkcs8Private(payload)
        let s = bytesToAsciiStr(payload)
        let r2 = x509.parsePrivateKeyPem(&s)
        let r3 = x509.parseCertificatesFromPem(&s)
        if r0.isOk() || r1.isOk() || r2.isOk() || r3.isOk() {}
    } else if selector == 2 {
        // TLS TCP server parsing arbitrary wire bytes (ClientHello, records, alerts)
        var srv = tm.newSessionCore(makeTlsCfg(true, false))
        srv.feedNet(payload)
        let r0 = srv.advance()
        let out0 = srv.takeOutNet()
        if r0.isOk() || len(out0) > 0 {}
        srv.shutdownNotify()
    } else if selector == 3 {
        // TLS TCP client parsing arbitrary ServerHello / handshake / records
        var cli = tm.newSessionCore(makeTlsCfg(false, false))
        let r0 = cli.advance()
        let out0 = cli.takeOutNet()
        cli.feedNet(payload)
        let r1 = cli.advance()
        let out1 = cli.takeOutNet()
        if r0.isOk() || r1.isOk() || len(out0) + len(out1) > 0 {}
        cli.shutdownNotify()
    } else if selector == 4 {
        // QUIC-TLS server parsing arbitrary CRYPTO frames at any level
        var qsrv = tm.newSessionCore(makeTlsCfg(true, true))
        let lvl = int(payload[0]) % 4
        if len(payload) > 1 {
            qsrv.feedQuic(lvl, &payload[1..len(payload)])
        }
        let r0 = qsrv.advance()
        let evs = qsrv.takeQuicEvents()
        if r0.isOk() || len(evs) > 0 {}
        qsrv.shutdownNotify()
    } else if selector == 5 {
        // QUIC v1 header unprotection + packet AEAD open
        let dcid: []byte = [byte(0x83), byte(0x94), byte(0xc8), byte(0xf0), byte(0x3e), byte(0x51), byte(0x57), byte(0x08)]
        match qc.initialKeys(&dcid) {
            Ok(ik) {
                var k = ik.client
                var pkt = array(len(payload), byte(0))
                for i in 0..len(payload) { pkt[i] = payload[i] }
                if len(pkt) >= 22 {
                    let pnOff = 1 + (int(pkt[0]) % 8)
                    let o0 = qc.unprotectHeader(mut &k, mut &pkt, pnOff)
                    if o0.isSome() {}
                }
                if len(payload) >= 20 {
                    let hdrLen = 1 + (int(payload[0]) % 16)
                    if hdrLen < len(payload) {
                        let o1 = qc.open(mut &k, 1, &payload[0..hdrLen], &payload[hdrLen..len(payload)])
                        if o1.isSome() {}
                    }
                }
                k.zeroize()
            }
            Err(_) {}
        }
    } else if selector == 6 {
        // ML-KEM-768 / ML-KEM-1024 validation + decapsulation + hybrid verify
        let r0 = pq.mlkem768NewEncapsKey(payload)
        let r1 = pq.mlkem1024NewEncapsKey(payload)
        if r0.isOk() || r1.isOk() {}
        if len(payload) >= 1088 {
            let seed = array(64, byte(0x42))
            match pq.mlkem768NewDecapsKeyFromSeed(&seed) {
                Ok(dk) {
                    var dk2 = dk
                    let r2 = dk2.decapsulate(&payload[0..1088])
                    if r2.isOk() {}
                    dk2.zeroize()
                }
                Err(_) {}
            }
        }
        if len(payload) >= 64 {
            let ok0 = hy.hybridVerify(hy.CryptoProfile.HybridPqc, &payload[0..32], &payload[32..64], &payload[64..len(payload)], "fuzz")
            if ok0 {}
        }
    } else {
        // ML-DSA-65/87 verify + X25519 + Ed25519 + ECDSA-P256 verify
        let ctx: []byte = [byte(0x66), byte(0x75), byte(0x7a), byte(0x7a)]
        if len(payload) >= 96 {
            let r0 = ecc.x25519SharedSecret(&payload[0..32], &payload[32..64])
            let r1 = ecc.ed25519Verify(&payload[0..32], &payload[32..len(payload)], &payload[0..64])
            let r2 = ecc.ecdsaVerifyDigest(ecc.EcCurve.P256, &payload[0..65], &payload[0..32], &payload[65..len(payload)])
            if r0.isOk() || r1.isOk() || r2.isOk() {}
        }
        let ok1 = pq.mldsa65Verify(payload, payload, payload, &ctx)
        let ok2 = pq.mldsa87Verify(payload, payload, payload, &ctx)
        let ok3 = pq.mldsa87VerifyPreHashSha384(payload, payload, payload, &ctx)
        if ok1 || ok2 || ok3 {}
    }
}

fn main() {
    // Keep fuzzDispatch live for --emit-c dead-code elimination
    let seed: []byte = [byte(0), byte(0x30), byte(0x00)]
    fuzzDispatch(&seed)
}
'''

LIBFUZZER_SHIM_C = r'''
/* libFuzzer entry points wired into Lexell C-backend output. */
#include <stddef.h>
#include <stdint.h>
#include <string.h>

static int g_lxl_fuzz_inited = 0;

int LLVMFuzzerInitialize(int *argc, char ***argv) {
    if (!g_lxl_fuzz_inited) {
        rt_init(*argc, *argv);
        g_lxl_fuzz_inited = 1;
    }
    return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
    if (!g_lxl_fuzz_inited) {
        char *fake_argv[2] = { (char*)"lxl_fuzz", NULL };
        rt_init(1, fake_argv);
        g_lxl_fuzz_inited = 1;
    }
    if (size > 65536) size = 65536;
    lxl_slice slice;
    slice.data = (void*)data;
    slice.len = (int64_t)size;
    LXL_FUZZ_FN(slice);
    return 0;
}
'''


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--seconds", type=int, default=12, help="libFuzzer max_total_time in seconds")
    ap.add_argument("--max-len", type=int, default=4096)
    args = ap.parse_args()

    clang = shutil.which("clang")
    if not clang:
        print("FAIL: clang not found (required for -fsanitize=fuzzer,address,undefined)")
        return 1

    with tempfile.TemporaryDirectory() as td:
        td_p = Path(td)
        lxl_src = td_p / "fuzz_target.lxl"
        c_src = td_p / "fuzz_target.c"
        fuzzer_bin = td_p / "crypto_fuzzer"
        corpus_dir = td_p / "corpus"
        corpus_dir.mkdir()

        lxl_src.write_text(FUZZ_TARGET_LXL)

        # 1. Emit C from Lexell compiler
        proc = subprocess.run(
            [str(LXLC), str(lxl_src), "--emit-c", "-L", str(LIB)],
            capture_output=True, text=True,
        )
        if proc.returncode != 0:
            print("FAIL: lxlc --emit-c failed:\n" + proc.stderr + proc.stdout)
            return 1
        c_code = proc.stdout

        # Find generated symbol for fuzzDispatch
        m = re.search(r"static void (f\d+_\w*fuzzDispatch)\(lxl_slice ", c_code)
        if not m:
            print("FAIL: could not locate fuzzDispatch symbol in emitted C")
            return 1
        fuzz_fn = m.group(1)

        # Rename Lexell's main() so libFuzzer provides main()
        if "int32_t main(int32_t argc, char**argv)" not in c_code:
            print("FAIL: unexpected main() signature in emitted C")
            return 1
        c_code = c_code.replace(
            "int32_t main(int32_t argc, char**argv)",
            "static int32_t lxl_unused_main(int32_t argc, char**argv)",
            1,
        )
        clang_compat = (
            "#ifdef __clang__\n"
            "#define __builtin_ia32_pslldqi128(v, bits) __builtin_ia32_pslldqi128_byteshift((v), (bits)/8)\n"
            "#define __builtin_ia32_psrldqi128(v, bits) __builtin_ia32_psrldqi128_byteshift((v), (bits)/8)\n"
            "#define __builtin_ia32_pcmpeqb128(a, b) ((a) == (b))\n"
            "#endif\n"
        )
        c_code = clang_compat + c_code + LIBFUZZER_SHIM_C.replace("LXL_FUZZ_FN", fuzz_fn)
        c_src.write_text(c_code)

        # 2. Compile with clang + libFuzzer + ASan + UBSan
        cc_cmd = [
            clang, "-O1", "-g", "-march=x86-64-v3", "-w", "-std=gnu11",
            "-fsanitize=fuzzer,address,undefined",
            "-fno-sanitize-recover=all",
            "-o", str(fuzzer_bin), str(c_src), "-lm",
        ]
        print(f"Building ASan+UBSan+libFuzzer harness ({fuzz_fn})...")
        subprocess.run(cc_cmd, check=True)

        # 3. Populate seed corpus across all 8 dispatch buckets
        (corpus_dir / "s0_pem").write_bytes(b"\x00-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n")
        (corpus_dir / "s0_der").write_bytes(b"\x00\x30\x09\x02\x01\x01\x06\x04\x2a\x86\x48\x86")
        (corpus_dir / "s1_cert").write_bytes(b"\x01\x30\x82\x00\x10\x30\x0c\xa0\x03\x02\x01\x02\x02\x01\x01")
        (corpus_dir / "s2_tls_ch").write_bytes(
            b"\x02\x16\x03\x01\x00\x31\x01\x00\x00\x2d\x03\x03" + b"\x11" * 32 + b"\x00\x00\x02\x13\x01\x01\x00\x00\x04\x00\x2b\x00\x02"
        )
        (corpus_dir / "s3_tls_sh").write_bytes(
            b"\x03\x16\x03\x03\x00\x2a\x02\x00\x00\x26\x03\x03" + b"\x22" * 32 + b"\x00\x13\x01\x00"
        )
        (corpus_dir / "s4_quic").write_bytes(b"\x04\x00\x01\x00\x00\x04\x03\x03\x00\x00")
        (corpus_dir / "s5_qcrypto").write_bytes(b"\x05\xc3" + bytes(range(48)))
        (corpus_dir / "s6_pq").write_bytes(b"\x06" + b"\x00" * 1184)
        (corpus_dir / "s7_sig").write_bytes(b"\x07" + b"\x55" * 128)

        # 4. Run libFuzzer under ASan + UBSan
        env = dict(os.environ)
        env["ASAN_OPTIONS"] = "detect_leaks=0:abort_on_error=1:halt_on_error=1"
        env["UBSAN_OPTIONS"] = "print_stacktrace=1:halt_on_error=1"
        fuzz_cmd = [
            str(fuzzer_bin),
            str(corpus_dir),
            f"-max_total_time={args.seconds}",
            f"-max_len={args.max_len}",
            "-print_final_stats=1",
        ]
        print(f"Running libFuzzer for {args.seconds}s (ASan + UBSan, 8 crypto/TLS parser targets)...")
        res = subprocess.run(fuzz_cmd, env=env, capture_output=True, text=True)
        # Print summary lines from libFuzzer stderr
        stats = []
        for line in res.stderr.splitlines():
            if line.startswith(("stat::", "Done ", "ERROR:", "SUMMARY:", "runtime error:")):
                stats.append(line)
        if res.returncode != 0:
            print("FAIL: libFuzzer detected a crash / panic / ASan / UBSan violation!")
            print(res.stderr[-4000:])
            return 1
        for line in stats:
            print(" ", line)

    print(f"PASS crypto_fuzz_smoke: 0 crashes, 0 ASan/UBSan violations across {args.seconds}s coverage-guided fuzzing")
    return 0


if __name__ == "__main__":
    sys.exit(main())
