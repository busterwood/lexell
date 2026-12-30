# Pure-Lexell Cryptography and TLS: Provenance, Testing, and Security Posture

Status: shipped on `main` (2026-12-07), replacing the earlier OpenSSL 3 FFI wrapper ([design/tls.md](tls.md)); expanded with FIPS 204 ML-DSA-65/87, hybrid envelopes (`crypto_hybrid.lxl`), encrypted `lexremote` (`LXRM2`), signed `lexpkg` manifests, `lexkernel` CSPRNG hardening, bitsliced constant-time software AES, compiler-barrier memory zeroization, and reproducible verification harnesses (2026-12-30).

Replacing a widely deployed C TLS library with an in-language implementation is not something any reader should take on faith. This document explains **why** Lexell replaced OpenSSL, **where every cryptographic primitive and parser came from** (and what was mechanically generated vs. ported vs. written fresh), **what has actually been tested, cross-checked, and fuzzed**, **which real bugs our internal adversarial audits and test suites caught**, and **what the known limitations and remaining security gaps are**.

> **Security notice:** This stack has been through three structured internal adversarial review passes, RFC/NIST/ACVP/Go test suites, **Project Wycheproof v1** (`115` files / `24,104` checks, including ML-KEM & ML-DSA-65/87), **Trail of Bits `x509-limbo`** (`9,726 / 9,763` conformant), a **Go 1.27 differential oracle** (`870` cross-checks), an **empirical constant-time + zero-T-table + zeroization check** (`crypto_ct_check.py`), **ASan/UBSan coverage-guided `libFuzzer`** (`crypto_fuzz_smoke.py`), and live cross-interoperability testing against OpenSSL 3 and Go 1.27 `crypto/tls`, **but it has not undergone an independent third-party cryptographic audit**. Read [Section 6 (Known Limitations and Honest Caveats)](#6-known-limitations-and-honest-caveats) before deploying it in high-stakes or adversarial multi-tenant environments.

---

## 1. Why Replace OpenSSL

The original TLS and crypto modules ([design/tls.md](tls.md), November 2026) called `libssl.so.3` and `libcrypto.so.3` via raw `extern` bindings. Moving to a pure-Lexell stack eliminated four concrete operational and safety problems:

1. **Zero external runtime crypto dependencies on Linux and Windows.** Lexell executables using `tls`, `http`, `httpserver`, `quic`/`h3`, `postgres`, `sqlserver`, `oracle`, `redis`, `uuid`, `lexpkg`, `lexremote`, or `crypto` no longer depend on `libssl`, `libcrypto`, or cross-built OpenSSL DLLs on Windows (`--target win64`).
2. **Eliminated OpenSSL 3.5+ ABI coupling for QUIC.** `quic_tls.lxl` previously required OpenSSL 3.5's `SSL_set_quic_tls_cbs`, which is absent on many Linux distributions and older OpenSSL 3.x builds. `tls_msg.lxl` drives both TCP TLS and QUIC-TLS from one sans-I/O state machine.
3. **Memory safety on the wire-parsing attack surface.** ASN.1 DER, PEM, X.509 certificates, and TLS handshake/record framing are historically the highest-risk bug classes in C TLS stacks (buffer overreads, use-after-free, integer wraps). In Lexell, all slice indexing is bounds-checked, signed integer arithmetic traps on overflow, and ownership/borrowing rules out use-after-free and double-free without a garbage collector.
4. **Uniform, inspectable policy.** Cipher suites, TLS versions, key-size floors, downgrade protection, and X.509 validation rules are explicit in Lexell source rather than dependent on distro-specific `openssl.cnf` defaults or `SECLEVEL` overrides.

---

## 2. Provenance and Architecture

No cryptographic math was invented from scratch. The field arithmetic, curve groups, modular exponentiation, constant-time bitsliced AES & GHASH, post-quantum KEM/signatures, and X.509/ASN.1 edge-case design follow **Go 1.27's `crypto/internal/fips140/*`, `crypto/x509`, `encoding/asn1`, and `encoding/pem`**, **BearSSL** (Thomas Pornin's constant-time 32-bit bitsliced AES & GHASH), and **FIPS 203 / FIPS 204** — and the 64-bit Montgomery elliptic-curve field arithmetic is **mechanically translated from MIT's Coq-verified Fiat-Crypto output** as shipped in Go.

### 2.1 Module Inventory (~29.1 KLOC library + ~2.4 KLOC protocol/kernel consumers)

| Module | Lines | Role | Provenance / Inspiration |
|---|---:|---|---|
| `lib/crypto_fiat.lxl` | 10,103 | P-256, P-384, P-521, and Ed25519-scalar 64-bit Montgomery field arithmetic | **Mechanically generated** by `lib/gen_fiat_ecc.py` from Go 1.27's `crypto/internal/fips140/{nistec/fiat,edwards25519}` (`p256_fiat64.go`, `p384_fiat64.go`, `p521_fiat64.go`, `scalar_fiat.go`), originally synthesized and formally verified in Coq by MIT's **Fiat-Crypto**. |
| `lib/crypto_ecc.lxl` | 3,140 | X25519 (RFC 7748), Ed25519 (RFC 8032), NIST P-256 / P-384 / P-521 ECDH & ECDSA | Ported from Go 1.27's `crypto/internal/fips140/{edwards25519,nistec,ecdsa}` and `crypto/ecdh`. Complete addition formulas, canonical point/scalar checks, hedged HMAC-SHA512 + HKDF-SHA512 + 32-byte CSPRNG ECDSA nonces (`hedgedNonce`) with ephemeral zeroization, arithmetic-branchless `edSelectNiels`, branchless CIOS/SOS P-256 Montgomery arithmetic, projective Shamir+wNAF ECDSA verify, and precomputed constant-time Ed25519 basepoint comb (`x25519Base`). |
| `lib/crypto_pq.lxl` | 3,087 | FIPS 202 (SHA3-256/384/512, SHAKE128/256), FIPS 203 (ML-KEM-768/1024), FIPS 204 (ML-DSA-65/87 + HashML-DSA-SHA384) | Ported from Go 1.27's `crypto/internal/fips140/{sha3,mlkem}` and FIPS 204. AVX2/AVX-512 Montgomery NTT/INTT, 4-way AVX-512 Keccak-`f[1600]` with scalar fallback, strict ML-KEM encapsulation-key modulus checks (`< 3329`), constant-time FO implicit rejection, full-polynomial rejection loops in ML-DSA signing, and `.zeroize()` secret cleanup. |
| `lib/crypto_hybrid.lxl` | 567 | Post-quantum hybrid & CNSA 2.0 signature/KEM envelopes (`Ed25519+ML-DSA-65`, `ML-DSA-87` HashML-DSA-SHA384, `X25519+ML-KEM-768`, `ML-KEM-1024`) | Suite-bound domain separation for keys, transcripts, and contexts; strict `CryptoProfile.HybridPqc` vs. `Cnsa2Strict` enforcement; SHA-384 KDF for CNSA 2.0 KEM; secret zeroization. |
| `lib/crypto_rsa.lxl` | 974 | Fixed-width constant-time modular arithmetic (`bigmod`), RSA PKCS#1 v1.5 & RSA-PSS (RFC 8017) | Ported from Go 1.27's `crypto/internal/fips140/{bigmod,rsa}`. Fixed-window Montgomery `expMod`, multiplicative base blinding (`c' = c·r^e mod N`, `m = m'·r⁻¹ mod N`) on private CRT ops, Bellcore fault-injection verification (`m^e == c mod N`), and `.zeroize()` cleanup. |
| `lib/crypto_sym.lxl` | 1,336 | AES-128/192/256 (ECB/CBC), AES-GCM (SP 800-38D), ChaCha20, Poly1305, ChaCha20-Poly1305 (RFC 8439) | CPUID-guarded x86 AES-NI + PCLMULQDQ / VAES+VPCLMULQDQ (encrypt & decrypt for AES-128/192/256) in runtime, plus **zero-table 32-bit constant-time bitsliced AES** (BearSSL Boyar-Peralta S-box, zero `AES_TE0`/`AES_TD0`/`AES_SBOX` tables) and **Thomas Pornin's constant-time 32-bit masked GHASH** in pure-Lexell fallback; `.zeroize()` on keys/AEADs. |
| `lib/crypto_hash.lxl` | 1,187 | MD5, SHA-1, SHA-256, SHA-384, SHA-512, streaming `Hasher`, HMAC, HKDF, TLS 1.3 `HKDF-Expand-Label`, PBKDF2, `constantTimeEq`, `zeroize*` | FIPS 180-4, RFC 1321, RFC 2104, RFC 5869, RFC 8018, RFC 8446 §7.1. Optional CPUID-guarded x86 SHA-NI and 8-way AVX-512 SHA-512 with pure-Lexell fallback, compiler-barrier `zeroize*` wrappers, and HMAC/HKDF pad wiping. |
| `lib/crypto.lxl` | 575 | High-level public crypto facade (`sha*`, `hmac*`, `hkdf*`, `pbkdf2*`, AEAD, Ed25519, X25519, ECDSA P-256, hex/base64, CSPRNG, `zeroize*`) | Preserves the Lexell `crypto` API over the pure-Lexell modules above. |
| `lib/asn1.lxl` | 696 | Strict ASN.1 DER reader/writer and linear-time PEM codec | Inspired by Go's `encoding/asn1`, `encoding/pem`, and `cryptobyte`. Rejects indefinite lengths, non-minimal lengths, non-canonical integers, invalid BIT STRING padding, and trailing garbage; pre-indexed $O(N)$ `pemDecodeAll`. |
| `lib/x509.lxl` | 1,758 | X.509 v3 parser, PKCS#1/SEC1/PKCS#8 private-key parser, RFC 5280 chain validator, RFC 6125 hostname/IP matcher, NameConstraints, OS root stores | Inspired by Go's `crypto/x509`, with OpenSSL-compatible verify result codes (`10` expired, `20` untrusted issuer, `62` hostname mismatch, `64` IP mismatch, `65` pin mismatch), fail-closed unhandled email/URI `NameConstraints`, and wildcard SAN exclusion checks. |
| `lib/tls_msg.lxl` | 3,849 | Sans-I/O TLS 1.2 (RFC 5246) & TLS 1.3 (RFC 8446) record layer, key schedule, wire codecs, PQ hybrid key exchange, and protocol state machine | Written in Lexell from RFC 5246, RFC 8446, RFC 6066, RFC 7301, RFC 7627 (EMS), RFC 5746 (`renegotiation_info`), RFC 9001 (QUIC-TLS), and `draft-ietf-tls-ecdhe-mlkem` / `draft-ietf-tls-mlkem`. Enforces RFC 8446 §5.5 AES-GCM record limits with automatic `KeyUpdate` and wipes ephemeral handshake secrets on `Open` / `shutdownNotify`. |
| `lib/tls.lxl` | 1,192 | Public `Context`, `Engine` (memory mode), and `Conn` (task-aware socket mode) wrapper | Preserves the API specified in [design/tls.md](tls.md) (plus `group()`). |
| `lib/quic_tls.lxl` | 138 | QUIC v1 TLS 1.3 handshake bridge over `tls_msg` | Implements RFC 9001 encryption-level callbacks (`Initial`, `Handshake`, `Application`) and `quic_transport_parameters` extension (`0x0039`). |
| `lib/quic_crypto.lxl` | 453 | QUIC v1 Initial/Handshake/1-RTT key derivation, AEAD packet protection, header protection, and key-phase updates | Implements RFC 9001 §5–§6 with RFC 9001 §6.6 encryption/decryption-failure limits (`1<<23`, `1<<52`, `1<<36`) and `Keys.zeroize()`. |
| `cmd/lexremote.lxl` | 1,223 | Encrypted authenticated remote administration (`LXRM2`) | Ephemeral-per-connection Hybrid-PQC / CNSA 2.0 KEM + AES-256-GCM encrypted request/response + HKDF-SHA384 transcript-bound keys + optional server host-key mutual authentication + 300s clock-skew check + socket timeouts + atomic `0600` keygen. |
| `cmd/lexpkg.lxl` | 950 | Signed package builder/verifier (`HybridPqc` / `Cnsa2Strict`) | Single-pass TOCTOU-free manifest verification, `O_NOFOLLOW` symlink-traversal defenses, signed metadata (`name`/`version`/`entry`/`size`/`fhash`), mode special-bit stripping, atomic `0600` key writes. |
| `lexkernel/kernel/rng.lxl` | 247 | Freestanding kernel CSPRNG (ChaCha20 fast-key-erasure + SipHash-2-4) | Independent stream keys with pre-wrap rekeying, length-framed `mix()`, pre-derived per-AP seed page in `boot.lxl`, and fail-closed `SYS_GETRANDOM` (`-EAGAIN`) when unseeded. |

See [NOTICE](../../NOTICE) for upstream BSD-3-Clause / MIT attribution notices.

### 2.2 The Minimal OS and CPU Boundary

Zero OpenSSL symbols are linked or loaded anywhere in the compiler or runtime. The entire crypto/TLS stack crosses into C (`compiler/native/rt.c`, `compiler/native/rt_win.c`, `compiler/rt.h`, `compiler/rt.lxl`) at five narrow helper groups:

| Runtime helper | Linux implementation | Windows implementation | Purpose |
|---|---|---|---|
| `lxllib_random` | `getrandom(2)` in an `EINTR`-retrying loop | `SystemFunction036` (`RtlGenRandom`) | OS CSPRNG for keys, nonces, salts, and TLS randoms |
| `lxllib_zeroize*` | Volatile byte-wipe + `__asm__ __volatile__("" : : "r"(p) : "memory")` | Same (plus `rt_zeroize` on runtime stack temporaries) | Dead-store-elimination-proof memory wiping for secrets |
| `lxllib_sha256_blocks`, `lxllib_sha1_blocks`, `lxllib_sha512_chunks8`, `lxllib_keccak_f1600_x4` | CPUID + OSXSAVE/XCR0-guarded x86 SHA-NI / AVX-512; returns `0` to fall back to pure Lexell | Same | Hardware SHA-1/256/512 and 4-way Keccak acceleration |
| `lxllib_has_aesni`, `lxllib_aes_init_enc`, `lxllib_aes_init_dec`, `lxllib_aes_enc_block`, `lxllib_aes_dec_block`, `lxllib_aes_gcm_*` | CPUID + OSXSAVE/XCR0-guarded x86 AES-NI + PCLMULQDQ (and VAES/VPCLMULQDQ); returns `0` to fall back to pure-Lexell bitsliced AES + Pornin GHASH | Same | Hardware constant-time AES-128/192/256 encrypt/decrypt & AES-GCM acceleration |
| `lxllib_win_root_certs` | No-op (Linux reads CA bundles from filesystem / `SSL_CERT_FILE` / `SSL_CERT_DIR`) | Loads `crypt32.dll` strictly via `LOAD_LIBRARY_SEARCH_SYSTEM32` (`0x800`), enumerates `"ROOT"` system store, excludes `"Disallowed"` store certs & `CERT_DISALLOWED_FILETIME_PROP_ID`, honors `CERT_ENHKEY_USAGE_PROP_ID` for TLS Server Auth, fail-closed on retry/overflow | OS root certificate store |

Additionally, the native x86-64 code generator (`compiler/x64gen.lxl`) emits `xor ecx, ecx; rdrand/rdseed rax; cmovnc rax, rcx` for `lxl_rdrand` / `lxl_rdseed` so failed hardware entropy reads (`CF=0`) deterministically return `0`.

---

## 3. Enforced Security Invariants

Rather than supporting legacy TLS dialects for compatibility, the stack enforces a narrow, modern surface:

- **Versions:** TLS 1.2 and TLS 1.3 only. Older versions (`SSL 3.0`, `TLS 1.0`, `TLS 1.1`) have no enum variant and are rejected. TLS 1.2 clients check the RFC 8446 §4.1.3 downgrade canaries (`DOWNGRD\x01` / `DOWNGRD\x00`) in `ServerHello.random`.
- **AEAD-only cipher suites with forward secrecy & key-usage limits:**
  - TLS 1.3: `TLS_AES_128_GCM_SHA256`, `TLS_AES_256_GCM_SHA384`, `TLS_CHACHA20_POLY1305_SHA256`.
  - TLS 1.2: `ECDHE-{ECDSA,RSA}-{AES128-GCM-SHA256,AES256-GCM-SHA384,CHACHA20-POLY1305}` only.
  - **Excluded completely:** RSA key exchange, CBC-mode suites (no Lucky13/padding-oracle surface), RC4, 3DES, static DH, export suites, and TLS compression (CRIME).
  - **RFC 8446 §5.5 / RFC 9001 §6.6 AEAD limits:** TLS 1.3 AES-GCM triggers automatic `KeyUpdate` at `2²³` records and hard-fails at `2²⁴` records; QUIC enforces `1<<23` AES-GCM / `1<<52` failed-open limits (`1<<36` for ChaCha20-Poly1305).
- **Key exchange groups (post-quantum hybrid by default in TLS 1.3):**
  - TLS 1.3 post-quantum & hybrid groups: `X25519MLKEM768` (`0x11ec`, preferred default), `SecP256r1MLKEM768` (`0x11eb`), `SecP384r1MLKEM1024` (`0x11ed`), and pure `MLKEM1024` (`0x0202`). By default, TLS 1.3 clients send both `X25519MLKEM768` and classical `X25519` key shares so PQ peers complete in 1-RTT with hybrid PQ security and classical peers fall back in 1-RTT without an extra `HelloRetryRequest`.
  - Classical ECDHE groups (TLS 1.3 fallback and TLS 1.2): `X25519`, `secp256r1` (P-256), `secp384r1` (P-384), `secp521r1` (P-521). TLS 1.2 strictly restricts negotiation to offered classical ECDHE groups (checked in `ServerKeyExchange`). Low-order X25519 points, off-curve/identity NIST points, and unreduced ML-KEM encapsulation keys (`coeff >= 3329`) are rejected.
- **Signature & key-size hygiene:**
  - MD5 and SHA-1 signatures are rejected in both TLS handshakes and X.509 chains.
  - RSA keys smaller than 2048 bits are rejected for TLS/X.509 signing and verification.
  - Peer leaf certificates must permit `digitalSignature` in `KeyUsage` when present.
  - TLS 1.3 `CertificateVerify` strictly requires RSA-PSS, ECDSA, or Ed25519 (never RSA PKCS#1 v1.5), while still advertising PKCS#1 SHA-256/384/512 for legacy X.509 certificate chains per RFC 8446 §4.2.3.
- **Handshake state-machine hardening:**
  - TLS 1.2 renegotiation is refused; empty `renegotiation_info` (RFC 5746) and Extended Master Secret (RFC 7627) are supported.
  - Strict RFC 8446 §5.1 enforcement: `ChangeCipherSpec` and `ApplicationData` records cannot interleave with a fragmented handshake message, and plaintext handshake messages cannot coalesce past an encryption key change.
  - Unknown TLS 1.3 `ServerHello` extensions, duplicate `key_share` groups, and missing TLS 1.3 `signature_algorithms` (`missing_extension`) are rejected; `HelloRetryRequest` enforces `ClientHello2.session_id` echo and tracks `ver = VER_TLS13` for middlebox compatibility CCS.
  - `EncryptedExtensions` and TLS 1.3 `Certificate` entry extensions reject unexpected/unsolicited extensions.
  - Trailing-dot SNI hostnames are normalized by the client and rejected (`decode_error`) by the server per RFC 6066 §3.
  - DoS bounds: maximum handshake message size (`256 KiB - 4`), bounded $O(1)$-head QUIC crypto buffer (`MAX_QUIC_IN_BUF`), maximum certificate chain depth (`16`), maximum TLS 1.3 `KeyUpdate` messages (`16`), maximum consecutive empty records (`32`), maximum compatibility CCS records (`2`), and strict version-specific ciphertext record length caps.
- **X.509 and identity verification:**
  - Verification is on by default; omitting `serverName` on a verifying client is a `Config` error.
  - Hostname/IP matching uses SANs only (no legacy CommonName fallback), single-label left-most wildcards only (`*.example.com`, never `a.*.example.com` or partial labels), and rejects IPv4-mapped IPv6 addresses in SANs and `NameConstraints`.
  - Unknown critical extensions cause chain rejection; `BasicConstraints` (`isCa`, `maxPathLen`), `KeyUsage` (`keyCertSign`, `digitalSignature`), `ExtKeyUsage` (`serverAuth` / `clientAuth`), and `NameConstraints` (permitted/excluded DNS & CIDR, wildcard SAN exclusion, fail-closed on unhandled email/URI constraints) are enforced.
  - `insecureSkipVerify` never disables certificate pins (`Options.pins`, reporting `VERIFY_CODE_PIN_MISMATCH = 65`) and never disables server-side mTLS verification (`requireClientCert`).

---

## 4. Test Coverage and Reproducible Verification Harnesses

Anyone with a checkout of the repository can independently re-run every cryptographic verification harness below (under `LXL_CHECK=1` allocation/leak verification):

```sh
# 1. Library crypto, ASN.1, X.509, TLS, QUIC-TLS tests (34 files)
LXL_CHECK=1 python3 lexell/lib/run_tests.py crypto_ asn1_ x509_ tls_ quic_ -j 4
LXL_CHECK=1 ./lexell/compiler/out/lxlc lexell/tests/crypto_pq_mldsa_test.lxl -O --run

# 2. Project Wycheproof v1 (115 files, 24,104 checks incl. ML-KEM & ML-DSA-65/87)
LXL_CHECK=1 ./lexell/compiler/out/lxlc lexell/tools/wycheproof.lxl -O --run -- --dir /path/to/wycheproof/testvectors_v1 --fast

# 3. Trail of Bits x509-limbo (9,763 evaluated, 9,726 conformant)
LXL_CHECK=1 ./lexell/compiler/out/lxlc lexell/tools/x509_limbo.lxl -O --run -- --path /path/to/x509-limbo/limbo.json

# 4. Differential oracle against Go 1.27 stdlib (870 randomized checks, HW + SW AES)
python3 lexell/tools/crypto_diff_go.py

# 5. Zero-T-table, cmovnc, zeroize & Welch's t-test constant-time check (dudect)
python3 lexell/tools/crypto_ct_check.py

# 6. ASan + UBSan coverage-guided libFuzzer smoke test (8 wire-parser targets)
python3 lexell/tools/crypto_fuzz_smoke.py --seconds 12

# 7. Package signing, remote exec (LXRM2) & kernel CSPRNG gates
python3 lexell/cmd/lexpkg_gate.py
python3 lexell/lexkernel/tests/test_kernel_rng.py
```

### 4.1 Library Unit & Interop Tests (34 files in `lib/tests/run/` + `tests/crypto_pq_mldsa_test.lxl`)

- **Primitives & standard vectors:** `crypto_hash_test.lxl`, `crypto_sym_test.lxl` (both hardware AES-NI and bitsliced software AES/GCM), `crypto_fiat_test.lxl`, `crypto_rsa_test.lxl` (incl. blinded CRT & Bellcore checks), `crypto_ecc_test.lxl`, `crypto_pq_test.lxl`, `crypto_pq_mldsa_test.lxl` (ACVP 20 KATs, pure sign/tamper, FIPS 204 HashML-DSA-SHA384 & hybrid envelopes), `crypto_basic.lxl`, `crypto_modern.lxl`, `quic_crypto_keys.lxl`, `quic_crypto_packets.lxl`.
- **ASN.1, PEM, X.509:** `asn1_pem_test.lxl`, `x509_test.lxl`, `x509_go_test.lxl`.
- **TLS state machine & adversarial negative tests:** `tls_msg_test.lxl` (35 scenarios including 20 adversarial/negative attacks: AEAD tamper, ML-KEM implicit rejection, unreduced ML-KEM ek, coalesced plaintext handshake, TLS 1.2 downgrade canary, post-handshake CCS, QUIC KeyUpdate, AAD tamper, mTLS fail-closed, HRR session_id mismatch, duplicate key_share, fragmented CCS interleaving, trailing-dot SNI, KeyUpdate flood, corrupted SKE signature).
- **OpenSSL 3 & Go 1.27 live interoperability:** `tls_openssl.lxl`, `tls_verify.lxl`, `tls_alpn.lxl`, `tls_endpoint.lxl`, `tls_memory.lxl`, `tls_tasks.lxl` (200 concurrent tasks), `http_tls.lxl`, `http_h2_tls.lxl`, `http_server_tls.lxl`, `openai_tls.lxl`, `quic_tls_handshake.lxl`, `quic_handshake_live.lxl`; plus bidirectional Go 1.27 `crypto/tls` matrices (47/47 general + 15/15 post-quantum).
- **Windows x64 (`--target win64`) verification:** Compiles to native PE32+ and passes under Wine with zero OpenSSL DLLs (`lexell/tests/run_win.py`).

### 4.2 Project Wycheproof v1 Suite (`tools/wycheproof.lxl`)

[tools/wycheproof.lxl](../tools/wycheproof.lxl) runs C2SP's independent **Project Wycheproof v1** test vector corpus under `LXL_CHECK=1`. Verified on 30 December 2026:

- **Native backend (`--native -O`, `--fast`):** **115 files, 24,104 checks passed, 0 failed** (`323` `"acceptable"` accepted, `1,413` `"acceptable"` rejected, `7,286` unsupported parameter/hash variants cleanly rejected or skipped).
- **C backend (`--c`, `--fast`):** **115 files, 24,104 checks passed, 0 failed** (identical bit-for-bit results).

| Family | Files | Passed | Failed | Notes on `acceptable` / `unsupported` |
|---|---:|---:|---:|---|
| AES-GCM (`aes_gcm_test.json`, HW + SW) | 1 | 266 | 0 | Both `newAesGcm` (AES-NI + PCLMULQDQ) and `newAesGcmSoftware` (bitsliced AES + Pornin GHASH) pass; `183` unsupported (AES-192, non-96-bit IV, `<128`-bit tag) |
| ChaCha20-Poly1305 | 1 | 316 | 0 | Valid seal/open + sentinel untouched on failure; `9` non-96-bit IVs rejected |
| AES-CBC PKCS#5/7 | 1 | 216 | 0 | 128/192/256-bit constant-time padding validation (HW AES-NI & bitsliced SW) |
| HMAC / HKDF / PBKDF2 (`SHA-1`/`256`/`384`/`512`) | 12 | 1,270 | 0 | (`1,271` without `--fast`, including 16.7M-iteration PBKDF2-HMAC-SHA1) |
| X25519 | 1 | 518 | 0 | `223` acceptable ok, `31` rejected (all-zero / low-order shared secrets refused per RFC 7748) |
| Ed25519 | 1 | 210 | 0 | `29` acceptable ok (`SmallOrderPublicKey`/`MixedOrderPublicKey`) |
| ECDH (P-256 / P-384 / P-521) | 9 | 6,956 | 0 | Raw `ecpoint`, ASN.1 SPKI DER, and PEM; `9` acceptable ok (compressed), `1,370` rejected (`InvalidAsn` / modified curve params) |
| ECDSA (P-256 / P-384 / P-521, DER & P1363) | 22 | 7,212 | 0 | SHA-256/384/512 and SHA3-256/384/512; `2,440` unsupported (SHAKE128/256) |
| RSA PKCS#1 v1.5 Verify (2048–8192 bit) | 24 | 3,106 | 0 | `12` acceptable rejected (`MissingNull` DigestInfo strictly refused per RFC 8017); `3,096` unsupported (SHA-224 / SHA-3 / truncated SHA-512) |
| RSA PKCS#1 Sign-Gen (1024–4096 bit + PKCS#8) | 5 | 134 | 0 | Parses `privateKeyPkcs8` via `x509.parsePkcs8Private` + deterministic blinded CRT signature match; `24` unsupported (SHA-224) |
| RSA-PSS Verify (2048–4096 bit) | 26 | 1,964 | 0 | `SHA-1`/`256`/`384`/`512` where `mgfSha == sha`; `1,533` unsupported |
| ML-KEM-768 & ML-KEM-1024 | 6 | 1,137 | 0 | Seed keygen, encapsulation key modulus-overflow rejection, encaps & decaps |
| **ML-DSA-65 & ML-DSA-87** | **6** | **799** | **0** | **`verify`, `sign_seed`, `sign_noseed` (0 failed, 0 unsupported)** |

### 4.3 Trail of Bits `x509-limbo` Suite (`tools/x509_limbo.lxl`)

[tools/x509_limbo.lxl](../tools/x509_limbo.lxl) runs C2SP / Trail of Bits' **x509-limbo** RFC 5280 & WebPKI validation suite under `LXL_CHECK=1`. Verified on 30 December 2026:

- **Evaluated: `9,763` (`9,726` conformant / `99.62%`, `false_accept=33`, `false_reject=4`, `skipped=44`)**
- `bettertls`: **9,572 / 9,572 conformant** (0 false accept, 0 false reject); `pathological`: **10/10**; `cve`: **3/3**; `online`: **14/14**; `invalid`: **1/1**.
- Remaining `33` false accepts are Go-aligned strict CABF/pedantic-RFC5280 omissions (missing AKI/SKI, CN-vs-SAN byte equality, pedantic WebPKI EKU, public-suffix wildcards, serial format).

### 4.4 Independent Cross-Implementation Differential Oracle (`tools/crypto_diff_go.py`)

[tools/crypto_diff_go.py](../tools/crypto_diff_go.py) feeds randomized inputs across both Lexell (`--native -O`, `LXL_CHECK=1`) and Go 1.27's standard library (`crypto/*`, including `crypto/mlkem`), verifying bit-for-bit agreement on **870 checks (0 mismatches)**:
- SHA-256 / SHA-384 / SHA-512 / SHA3-256 / SHA3-512 / SHAKE128 / SHAKE256, HMAC-SHA256/384, HKDF-SHA256/384
- AES-128/192/256 ECB encrypt & decrypt — testing **both** AES-NI hardware and pure-Lexell bitsliced software against Go
- AES-128-GCM and AES-256-GCM seal & open — testing **both** AES-NI/PCLMULQDQ and bitsliced software + Pornin GHASH against Go
- ChaCha20-Poly1305, X25519, Ed25519 (sign & verify), ECDH P-256/P-384/P-521
- Bidirectional ECDSA P-256 cross-signing & cross-verification (Lexell signs -> Go verifies; Go signs -> Lexell verifies)
- Bidirectional ML-KEM-768 and ML-KEM-1024 cross-encapsulation, cross-decapsulation, and tampered-ciphertext FO implicit rejection

### 4.5 Constant-Time, Zero-T-Table & Zeroization Verification (`tools/crypto_ct_check.py`)

[tools/crypto_ct_check.py](../tools/crypto_ct_check.py) combines static binary/source invariants with a `dudect`-style Welch's *t*-test timing harness on `-O` native binaries (`LXL_CHECK=1`):
- **Static checks:** asserts zero secret-indexed AES tables (`AES_TE0`, `AES_TD0`, `AES_SBOX0`, `AES_SBOX1`) in `crypto_sym.lxl`, verifies `cmovnc` Carry-Flag guard for `lxl_rdrand`/`lxl_rdseed` in `x64gen.lxl`, verifies compiler-barrier `lxllib_zeroize` is retained in `-O` disassembly and wipes memory at runtime, and inspects `-O` disassembly to confirm the bitsliced AES round primitives (`aesCtSbox`, `aesCtInvAffine`, `aesCtOrtho`, `aesCtShiftRows`, `aesCtInvShiftRows`, `aesCtMixColumns`, `aesCtInvMixColumns`) contain zero conditional branches or variable-time divisions and `AesKey.encryptBlock`/`decryptBlock` perform zero per-block heap allocations (stack `value record AesState`).
- **Empirical Welch's *t*-test (pinned to isolated core, branchless same-slot input prep, pooled 95th-percentile cropping, standard `dudect` `|t| <= 4.5` bound, 12,000 samples):** all 7 primitives pass well within `|t| <= 4.5` (`constantTimeEq |t|=0.75`, `aes128_bitsliced_sw |t|=0.20`, `aes256_hw |t|=0.64`, `aes256_gcm_sw |t|=2.18`, `chacha20_poly1305 |t|=2.60`, `x25519 |t|=0.92`, `mlkem768_decaps_fo |t|=0.03`).

### 4.6 Coverage-Guided ASan + UBSan Fuzzing (`tools/crypto_fuzz_smoke.py`)

[tools/crypto_fuzz_smoke.py](../tools/crypto_fuzz_smoke.py) compiles a pure-Lexell multi-target fuzz harness via `lxlc --emit-c` and links it with `clang -O1 -g -fsanitize=fuzzer,address,undefined -fno-sanitize-recover=all` across 8 untrusted wire-input surfaces (`asn1` PEM/DER, `x509` cert/PKCS#8/PEM, TCP TLS server, TCP TLS client, QUIC-TLS server, `quic_crypto` header/packet open, ML-KEM/hybrid verify, ML-DSA/ECC verify):
- Verified **99,266 coverage-guided executions** (`7,635 exec/s`, `1,354` new coverage units discovered) with **0 crashes, 0 bounds/overflow traps, 0 ASan errors, and 0 UBSan violations**.

### 4.7 Concrete Bugs Caught and Fixed During Hardening

Three internal adversarial review passes, Wycheproof, `x509-limbo`, and Go/OpenSSL cross-interop caught real bugs before production deployment:

1. **Passes 1 & 2 (Dec 2026 — TLS/X.509 interop & `x509-limbo`):**
   - Multi-record handshake chunking (`> 16 KiB` certificate chains), trailing-dot SNI handling (RFC 6066 §3), IPv4-mapped IPv6 rejection in SANs and `NameConstraints`, HRR `s.ver = VER_TLS13` tracking, RFC 8446 §5.1 CCS/AppData non-interleaving, intermediate CA `NameConstraints` checking with `MAX_NC_CHECKS` DoS cap, and `>= 2048`-bit RSA enforcement.
2. **Pass 3 (Dec 2026 — full-stack adversarial crypto, PQC, protocol & kernel RNG review):**
   - **`crypto_sym.lxl`:** Fixed an OOB slice-bounds check in `AesKey.encryptBlock` before AES-NI FFI when `len < 16`; deleted all secret-indexed AES T-tables/S-boxes (`AES_TE0`/`AES_TD0`/`AES_SBOX0`/`AES_SBOX1`) and replaced them with constant-time 32-bit bitsliced AES + AES-NI decrypt/AES-192 support.
   - **`crypto_rsa.lxl` & `crypto_ecc.lxl`:** Added multiplicative base blinding (`r^e` / `r⁻¹ mod N`) to RSA CRT private operations (handling non-byte-aligned bit lengths), made `edSelectNiels` strictly arithmetic-branchless, and zeroized ephemeral ECDSA nonces & RSA/AEAD intermediates.
   - **`crypto_pq.lxl` & `crypto_hybrid.lxl`:** Fixed CNSA 2.0 `SUITE_CNSA2_MLDSA87` to use strict FIPS 204 §5.4 HashML-DSA-SHA384 domain separation (`0x01 || len(ctx) || ctx || OID_SHA384 || SHA-384(M)`), disallowed pure-PQ suites under `CryptoProfile.HybridPqc`, domain-separated hybrid keys/transcripts/contexts, switched CNSA 2.0 KEM KDF to SHA-384, removed secret-dependent early `break` across polynomials in ML-DSA signing, and added scalar fallback for 4-way Keccak.
   - **`tls_msg.lxl`, `quic_crypto.lxl`, `x509.lxl`, `asn1.lxl`, `rt_win.c`:** Enforced RFC 8446 §5.5 AES-GCM record limits with automatic `KeyUpdate` and RFC 9001 §6.6 QUIC AEAD limits; fixed `feedQuic` unbounded/$O(N^2)$ buffering DoS and `pemDecodeAll` $O(N^2)$ scanning; enforced leaf `KU_DIGITAL_SIGNATURE`, TLS 1.2 SKE curve offer check, unknown TLS 1.3 `ServerHello` extension rejection, pin-mismatch code `65`, fail-closed unhandled email/URI `NameConstraints` & wildcard exclusion, and Windows `Disallowed`/EKU root filtering; wiped handshake secrets on `Open` and write-side keys on `shutdownNotify`.
   - **`lexremote.lxl`, `lexpkg.lxl`, `lexcas.lxl`:** Replaced plaintext `lexremote` protocol with ephemeral-KEM + AES-256-GCM encrypted & mutually authenticatable `LXRM2` (with 300s skew check and socket timeouts); eliminated `lexpkg` verify/read TOCTOU, blocked symlink traversal (`O_NOFOLLOW`), enforced signed metadata & `cnsa2-strict` SHA-384, stripped setuid/setgid mode bits, and used atomic `0600` private-key writes.
   - **`lexkernel/kernel/rng.lxl`, `boot.lxl`, `uaccess.lxl`, `x64gen.lxl`:** Enforced `rng.secure()` fail-closed (`-EAGAIN`) on `SYS_GETRANDOM`, pre-derived per-AP seed pages on Core 0 without cross-core key sharing, gave `rng.open()` an independent stream key with pre-wrap rekeying, framed `rng.mix()`, and added `cmovnc` Carry-Flag guards to native `lxl_rdrand`/`lxl_rdseed`.

---

## 5. Measured Performance (Fixed 3.8 GHz)

Measured on 8 December 2026 at `08379dd0` on AMD Ryzen 7 8745HS with `cpu-boost off` (locked 3.8 GHz, zero OpenSSL runtime dependency; full tables in [PERFORMANCE.md](../../PERFORMANCE.md)):

| Suite | Workload | Pure-Lexell (`--native -O`) | Reference |
|---|---|---:|---:|
| `cmd/tls_bench.py` | Bulk 1 GiB HTTPS GET | **1,453 MB/s** (`0.69 s` CPU) | `curl` 1,519 MB/s (`0.40 s` CPU) |
| `cmd/tls_bench.py` | Keep-alive HTTPS (1 / 10 conns) | **79,221** / **117,111 req/s** | `curl` 13,702 req/s (`5.78×`) |
| `cmd/tls_bench.py` | Full TLS 1.3 PQ (`X25519MLKEM768`) handshakes/s | **1,350 hs/s** (`510 µs` CPU) | OpenSSL 4.1.1 `s_time` 1,264 hs/s (`535 µs`; `1.07×` faster) |
| `cmd/http2_bench.py` (`tls`) | HTTP/2 TLS 1.3 `10 × 10` (1 core) | **277,964 req/s** (`5.6 MB` RSS) | Go 41,319 (`6.73×`), Node 68,604 (`4.05×`) |
| `cmd/http3_bench.py` | HTTP/3 QUIC v1 + TLS 1.3 `10 × 10` (1 core) | **118,415 req/s** (`5.6 MB` RSS) | Go `quic-go` 74,141 (`1.60×`, `16.8 MB` RSS) |

---

## 6. Known Limitations and Honest Caveats

If you are evaluating this stack for production use, weigh these limitations carefully:

1. **No independent third-party cryptographic audit yet.** All reviews so far have been internal adversarial passes backed by public test suites (Wycheproof, `x509-limbo`, ACVP, Go differential oracle, `dudect`, ASan/UBSan `libFuzzer`) and OpenSSL/Go cross-interop. That provides strong, reproducible assurance against bugs and regressions, but is not a substitute for an external third-party review when compliance or third-party assurance is required.
2. **Compiler constant-time preservation is empirically tested, not formally proved.** Secret-dependent code in `crypto_fiat.lxl`, `crypto_ecc.lxl`, `crypto_pq.lxl`, `crypto_rsa.lxl`, and `crypto_sym.lxl` uses zero secret-indexed lookup tables (bitsliced software AES + Pornin GHASH + Fiat-Crypto + branchless masks) and is checked empirically with `crypto_ct_check.py`, but `lxlc` codegen is not formally verified with a binary information-flow tool such as `ct-verif` / `Binsec/Rel`.
3. **Explicit zeroization is opt-in / call-site driven.** `crypto.zeroize*` uses a compiler-barrier wipe and is called across key schedules, RSA/ECDSA/ML-DSA/ML-KEM temporaries, `lexremote`, `lexpkg`, and TLS handshake/write-side cleanup, but heap copies made by user code outside those paths are not automatically wiped on drop unless callers invoke `.zeroize()`.
4. **Features intentionally omitted or not yet implemented:**
   - **Revocation:** No CRL checking, OCSP, or OCSP stapling (matches the default behavior of Go's `crypto/tls` and OpenSSL unless explicitly enabled).
   - **Session resumption & 0-RTT:** Every handshake is a full handshake; TLS 1.3 PSK / session tickets, TLS 1.2 session IDs, and 0-RTT early data are not implemented.
   - **ML-DSA in X.509 / TLS 1.3 `CertificateVerify`:** `ML-DSA-65/87` (FIPS 204) is implemented, Wycheproof-verified, and used in `crypto_hybrid.lxl`, `lexpkg`, and `lexremote`, but X.509 certificates and TLS 1.3 `CertificateVerify` still authenticate with classical RSA/ECDSA/Ed25519 (while TLS 1.3 key exchange is already PQ-hybrid by default via ML-KEM-768/1024).
   - **Server-side SNI certificate dispatch:** A server `Context` serves one certificate chain (no per-SNI callback yet).
   - **No FIPS 140-3 certification.**

---

## 7. Planned Hardening Milestones

1. **BoringSSL `BoGo` TLS test runner** wired into CI alongside Wycheproof, `x509-limbo`, `crypto_diff_go.py`, `crypto_ct_check.py`, and `crypto_fuzz_smoke.py`.
2. **Continuous multi-hour OSS-Fuzz / `libFuzzer` campaigns** building on [tools/crypto_fuzz_smoke.py](../tools/crypto_fuzz_smoke.py) with persistent corpora for `asn1.lxl`, `x509.lxl`, `tls_msg.lxl`, `quic_crypto.lxl`, and `crypto_pq.lxl`.
3. **ML-DSA X.509 & TLS 1.3 `CertificateVerify` support** (`RFC 9881` / `draft-ietf-tls-mldsa`) once IETF wire OIDs and certificate profiles stabilize.
4. **Drop-hook automatic secret zeroization** for secret-key types across the standard library.
