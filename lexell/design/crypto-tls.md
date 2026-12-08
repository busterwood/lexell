# Pure-Lexell Cryptography and TLS: Provenance, Testing, and Security Posture

Status: shipped on `main` (2026-12-07), replacing the earlier OpenSSL 3 FFI wrapper ([design/tls.md](tls.md)).

Replacing a widely deployed C TLS library with an in-language implementation is not something any reader should take on faith. This document explains **why** Lexell replaced OpenSSL, **where every cryptographic primitive and parser came from** (and what was mechanically generated vs. ported vs. written fresh), **what has actually been tested and cross-interoperated**, **which real bugs our audits and interop tests caught**, and **what the known limitations and remaining security gaps are**.

> **Security notice:** This stack has been through two structured internal audit passes, RFC/NIST/Go test suites, **Project Wycheproof v1** (`23,306` checks) and **Trail of Bits `x509-limbo`** (`9,726 / 9,763` conformant), and live cross-interoperability testing against OpenSSL 3 and Go 1.27 `crypto/tls`, **but it has not undergone an independent third-party cryptographic audit**. Read [Section 6 (Known Limitations and Honest Caveats)](#6-known-limitations-and-honest-caveats) before deploying it in high-stakes or adversarial multi-tenant environments.

---

## 1. Why Replace OpenSSL

The original TLS and crypto modules ([design/tls.md](tls.md), November 2026) called `libssl.so.3` and `libcrypto.so.3` via raw `extern` bindings. Moving to a pure-Lexell stack eliminated four concrete operational and safety problems:

1. **Zero external runtime crypto dependencies on Linux and Windows.** Lexell executables using `tls`, `http`, `httpserver`, `quic`/`h3`, `postgres`, `sqlserver`, `oracle`, `redis`, `uuid`, or `crypto` no longer depend on `libssl`, `libcrypto`, or cross-built OpenSSL DLLs on Windows (`--target win64`).
2. **Eliminated OpenSSL 3.5+ ABI coupling for QUIC.** `quic_tls.lxl` previously required OpenSSL 3.5's `SSL_set_quic_tls_cbs`, which is absent on many Linux distributions and older OpenSSL 3.x builds. `tls_msg.lxl` drives both TCP TLS and QUIC-TLS from one sans-I/O state machine.
3. **Memory safety on the wire-parsing attack surface.** ASN.1 DER, PEM, X.509 certificates, and TLS handshake/record framing are historically the highest-risk bug classes in C TLS stacks (buffer overreads, use-after-free, integer wraps). In Lexell, all slice indexing is bounds-checked, signed integer arithmetic traps on overflow, and ownership/borrowing rules out use-after-free and double-free without a garbage collector.
4. **Uniform, inspectable policy.** Cipher suites, TLS versions, key-size floors, downgrade protection, and X.509 validation rules are explicit in Lexell source rather than dependent on distro-specific `openssl.cnf` defaults or `SECLEVEL` overrides.

---

## 2. Provenance and Architecture

No cryptographic math was invented from scratch. The field arithmetic, curve groups, modular exponentiation, constant-time GHASH, and X.509/ASN.1 edge-case design follow **Go 1.27's `crypto/internal/fips140/*`, `crypto/x509`, `encoding/asn1`, and `encoding/pem`** — and the 64-bit Montgomery elliptic-curve field arithmetic is **mechanically translated from MIT's Coq-verified Fiat-Crypto output** as shipped in Go.

### 2.1 Module Inventory (~26.0 KLOC)

| Module | Lines | Role | Provenance / Inspiration |
|---|---:|---|---|
| `lib/crypto_fiat.lxl` | 10,103 | P-256, P-384, P-521, and Ed25519-scalar 64-bit Montgomery field arithmetic | **Mechanically generated** by `lib/gen_fiat_ecc.py` from Go 1.27's `crypto/internal/fips140/{nistec/fiat,edwards25519}` (`p256_fiat64.go`, `p384_fiat64.go`, `p521_fiat64.go`, `scalar_fiat.go`), originally synthesized and formally verified in Coq by MIT's **Fiat-Crypto**. |
| `lib/crypto_ecc.lxl` | 3,099 | X25519 (RFC 7748), Ed25519 (RFC 8032), NIST P-256 / P-384 / P-521 ECDH & ECDSA | Ported from Go 1.27's `crypto/internal/fips140/{edwards25519,nistec,ecdsa}` and `crypto/ecdh`. Complete addition formulas, canonical point/scalar checks, hedged HMAC-SHA512 + HKDF-SHA512 + 32-byte CSPRNG ECDSA nonces (`hedgedNonce`), branchless CIOS/SOS P-256 Montgomery arithmetic, projective Shamir+wNAF ECDSA verify (wNAF-7/wNAF-5, binary GCD scalar inverse), and precomputed constant-time Ed25519 basepoint comb (`x25519Base`). |
| `lib/crypto_pq.lxl` | 1,502 | FIPS 202 (SHA3-256/384/512, SHAKE128/256) and FIPS 203 (ML-KEM-768, ML-KEM-1024) | Ported from Go 1.27's `crypto/internal/fips140/{sha3,mlkem}`. AVX2 8-wide signed-`i32` Montgomery NTT/INTT, specialized `k=3` `nttDot`, lane-based Keccak-`f[1600]`, Barrett-inlined compress/decompress, strict encapsulation-key modulus checks (`< 3329`), and constant-time FO implicit rejection. |
| `lib/crypto_rsa.lxl` | 833 | Fixed-width constant-time modular arithmetic (`bigmod`), RSA PKCS#1 v1.5 & RSA-PSS (RFC 8017) | Ported from Go 1.27's `crypto/internal/fips140/{bigmod,rsa}`. Fixed-window Montgomery `expMod`, CRT signing with Bellcore fault-injection verification (`m^e == c mod N`). |
| `lib/crypto_sym.lxl` | 953 | AES-128/192/256 (ECB/CBC), AES-GCM (SP 800-38D), ChaCha20, Poly1305, ChaCha20-Poly1305 (RFC 8439) | AES per FIPS 197 with CPUID-guarded x86 AES-NI + PCLMULQDQ (4-way CTR, 8-way Karatsuba GHASH) in runtime and pure-Lexell fallback using **Thomas Pornin's constant-time 32-bit masked GHASH** (BearSSL / Go `fips140/aes/gcm`); ChaCha20-Poly1305 ported from Go. |
| `lib/crypto_hash.lxl` | 1,120 | MD5, SHA-1, SHA-256, SHA-384, SHA-512, streaming `Hasher`, HMAC, HKDF, TLS 1.3 `HKDF-Expand-Label`, PBKDF2, `constantTimeEq` | FIPS 180-4, RFC 1321, RFC 2104, RFC 5869, RFC 8018, RFC 8446 §7.1. Optional CPUID-guarded x86 SHA-NI block compression in runtime with pure-Lexell fallback, unrolled rolling-schedule `sha512Block`, zero-alloc `Hasher.reset`/`finalizeInto`, and `Hmac.expandLabel` reuse. |
| `lib/crypto.lxl` | 561 | High-level public crypto facade (`sha*`, `hmac*`, `hkdf*`, `pbkdf2*`, AEAD, Ed25519, X25519, ECDSA P-256, hex/base64, CSPRNG) | Preserves the existing Lexell `crypto` API over the pure-Lexell modules above. |
| `lib/asn1.lxl` | 670 | Strict ASN.1 DER reader/writer and PEM codec | Inspired by Go's `encoding/asn1`, `encoding/pem`, and `cryptobyte`. Rejects indefinite lengths, non-minimal lengths, non-canonical integers, invalid BIT STRING padding, and trailing garbage. |
| `lib/x509.lxl` | 1,694 | X.509 v3 parser, PKCS#1/SEC1/PKCS#8 private-key parser, RFC 5280 chain validator, RFC 6125 hostname/IP matcher, NameConstraints, OS root stores | Inspired by Go's `crypto/x509` verification rules and error taxonomy, with OpenSSL-compatible verify result codes (`10` expired, `20` untrusted issuer, `62` hostname mismatch, `64` IP mismatch). |
| `lib/tls_msg.lxl` | 3,722 | Sans-I/O TLS 1.2 (RFC 5246) & TLS 1.3 (RFC 8446) record layer, key schedule, wire codecs, PQ hybrid key exchange, and protocol state machine | Written in Lexell from RFC 5246, RFC 8446, RFC 6066, RFC 7301, RFC 7627 (EMS), RFC 5746 (`renegotiation_info`), RFC 9001 (QUIC-TLS), and `draft-ietf-tls-ecdhe-mlkem` / `draft-ietf-tls-mlkem`, with precomputed RFC 8446 empty/early/derived secrets. |
| `lib/tls.lxl` | 1,192 | Public `Context`, `Engine` (memory mode), and `Conn` (task-aware socket mode) wrapper | Preserves the API specified in [design/tls.md](tls.md) (plus `group()`). |
| `lib/quic_tls.lxl` | 138 | QUIC v1 TLS 1.3 handshake bridge over `tls_msg` | Implements RFC 9001 encryption-level callbacks (`Initial`, `Handshake`, `Application`) and `quic_transport_parameters` extension (`0x0039`). |
| `lib/quic_crypto.lxl` | 404 | QUIC v1 Initial/Handshake/1-RTT key derivation, AEAD packet protection, header protection, and key-phase updates | Implements RFC 9001 §5–§6 over `crypto_hash` and `crypto_sym`. |

See [NOTICE](../../NOTICE) for upstream BSD-3-Clause / MIT attribution notices.

### 2.2 The Minimal OS and CPU Boundary

Zero OpenSSL symbols are linked or loaded anywhere in the compiler or runtime. The entire crypto/TLS stack crosses into C (`compiler/native/rt.c`, `compiler/native/rt_win.c`, `compiler/rt.lxl`) at four narrow helper groups:

| Runtime helper | Linux implementation | Windows implementation | Purpose |
|---|---|---|---|
| `lxllib_random` | `getrandom(2)` in an `EINTR`-retrying loop | `SystemFunction036` (`RtlGenRandom`) | OS CSPRNG for keys, nonces, salts, and TLS randoms |
| `lxllib_sha256_blocks`, `lxllib_sha1_blocks` | CPUID-guarded x86 SHA-NI (`sha,sse4.1,ssse3`); returns `0` to fall back to pure Lexell | Same | Hardware SHA-1/SHA-256 block acceleration |
| `lxllib_has_aesni`, `lxllib_aes_init_enc`, `lxllib_aes_enc_block`, `lxllib_aes_gcm_init`, `lxllib_aes_gcm_seal`, `lxllib_aes_gcm_open` | CPUID-guarded x86 AES-NI + PCLMULQDQ (`aes,pclmul,ssse3,sse4.1`); returns `0` to fall back to pure Lexell | Same | Hardware constant-time AES-128/256 block & AES-GCM (4-way CTR + 8-way Karatsuba GHASH) acceleration |
| `lxllib_win_root_certs` | No-op (Linux reads CA bundles from filesystem / `SSL_CERT_FILE` / `SSL_CERT_DIR`) | Loads `crypt32.dll` strictly via `LOAD_LIBRARY_SEARCH_SYSTEM32` (`0x800`), enumerates `"ROOT"` system store via `CertOpenSystemStoreW` / `CertEnumCertificatesInStore`, fail-closed on retry/overflow | OS root certificate store |

---

## 3. Enforced Security Invariants

Rather than supporting legacy TLS dialects for compatibility, the stack enforces a narrow, modern surface:

- **Versions:** TLS 1.2 and TLS 1.3 only. Older versions (`SSL 3.0`, `TLS 1.0`, `TLS 1.1`) have no enum variant and are rejected. TLS 1.2 clients check the RFC 8446 §4.1.3 downgrade canaries (`DOWNGRD\x01` / `DOWNGRD\x00`) in `ServerHello.random`.
- **AEAD-only cipher suites with forward secrecy:**
  - TLS 1.3: `TLS_AES_128_GCM_SHA256`, `TLS_AES_256_GCM_SHA384`, `TLS_CHACHA20_POLY1305_SHA256`.
  - TLS 1.2: `ECDHE-{ECDSA,RSA}-{AES128-GCM-SHA256,AES256-GCM-SHA384,CHACHA20-POLY1305}` only.
  - **Excluded completely:** RSA key exchange, CBC-mode suites (no Lucky13/padding-oracle surface), RC4, 3DES, static DH, export suites, and TLS compression (CRIME).
- **Key exchange groups (post-quantum hybrid by default in TLS 1.3):**
  - TLS 1.3 post-quantum & hybrid groups: `X25519MLKEM768` (`0x11ec`, preferred default), `SecP256r1MLKEM768` (`0x11eb`), `SecP384r1MLKEM1024` (`0x11ed`), and pure `MLKEM1024` (`0x0202`). By default, TLS 1.3 clients send both `X25519MLKEM768` and classical `X25519` key shares so PQ peers complete in 1-RTT with hybrid PQ security and classical peers fall back in 1-RTT without an extra `HelloRetryRequest`.
  - Classical ECDHE groups (TLS 1.3 fallback and TLS 1.2): `X25519`, `secp256r1` (P-256), `secp384r1` (P-384), `secp521r1` (P-521). TLS 1.2 strictly restricts negotiation to classical ECDHE groups. Low-order X25519 points, off-curve/identity NIST points, and unreduced ML-KEM encapsulation keys (`coeff >= 3329`) are rejected.
- **Signature & key-size hygiene:**
  - MD5 and SHA-1 signatures are rejected in both TLS handshakes and X.509 chains.
  - RSA keys smaller than 2048 bits are rejected for TLS/X.509 verification.
  - TLS 1.3 `CertificateVerify` strictly requires RSA-PSS, ECDSA, or Ed25519 (never RSA PKCS#1 v1.5), while still advertising PKCS#1 SHA-256/384/512 for legacy X.509 certificate chains per RFC 8446 §4.2.3.
- **Handshake state-machine hardening:**
  - TLS 1.2 renegotiation is refused; empty `renegotiation_info` (RFC 5746) and Extended Master Secret (RFC 7627) are supported.
  - Strict RFC 8446 §5.1 enforcement: `ChangeCipherSpec` and `ApplicationData` records cannot interleave with a fragmented handshake message, and plaintext handshake messages cannot coalesce past an encryption key change.
  - Duplicate `key_share` groups are rejected; `HelloRetryRequest` enforces `ClientHello2.session_id` echo and tracks `ver = VER_TLS13` for middlebox compatibility CCS.
  - `EncryptedExtensions` and TLS 1.3 `Certificate` entry extensions reject unexpected/unsolicited extensions.
  - Trailing-dot SNI hostnames are normalized by the client and rejected (`decode_error`) by the server per RFC 6066 §3.
  - DoS bounds: maximum handshake message size (`256 KiB - 4`), maximum certificate chain depth (`16`), maximum TLS 1.3 `KeyUpdate` messages (`16`), maximum consecutive empty records (`32`), maximum compatibility CCS records (`2`), and strict version-specific ciphertext record length caps.
- **X.509 and identity verification:**
  - Verification is on by default; omitting `serverName` on a verifying client is a `Config` error.
  - Hostname/IP matching uses SANs only (no legacy CommonName fallback), single-label left-most wildcards only (`*.example.com`, never `a.*.example.com` or partial labels), and rejects IPv4-mapped IPv6 addresses in SANs and `NameConstraints`.
  - Unknown critical extensions cause chain rejection; `BasicConstraints` (`isCa`, `maxPathLen`), `KeyUsage` (`keyCertSign`), `ExtKeyUsage` (`serverAuth` / `clientAuth`), and `NameConstraints` (permitted/excluded DNS & CIDR) are enforced.
  - `insecureSkipVerify` never disables certificate pins (`Options.pins`) and never disables server-side mTLS verification (`requireClientCert`).

---

## 4. Test Coverage and Empirical Evidence

The repository ships **26 dedicated crypto, ASN.1, X.509, TLS, and QUIC-TLS test files** containing **421 `// expect:` checks** under `lexell/lib/tests/run/`, all run under `LXL_CHECK=1` (runtime allocation/leak verification) on both the native x86-64 backend and the C backend, plus Windows x64 cross-compilation verification under Wine.

### 4.1 Cryptographic Primitives and Standard Vectors (10 files, 212 checks)

| Test file | Checks | What is verified |
|---|---:|---|
| `crypto_hash_test.lxl` | 20 | FIPS 180-4 / RFC 1321 / RFC 4231 / RFC 5869 / RFC 6070 / RFC 8446 vectors for MD5, SHA-1, SHA-256, SHA-384, SHA-512, HMAC, HKDF, `HKDF-Expand-Label`, PBKDF2; streaming vs. one-shot parity across 55/56/64/119/120/128-byte block boundaries; `Hasher.cloneState`; SHA-NI vs. pure-Lexell equivalence. |
| `crypto_sym_test.lxl` | 14 | FIPS 197 AES-128/192/256; NIST SP 800-38D AES-GCM (empty/multi-block/AAD/tag-tamper/wrong-nonce); RFC 8439 ChaCha20, Poly1305, and ChaCha20-Poly1305 (including 32-bit counter wrap boundary and Go's multi-block/tag-forgery cases); AES-CBC PKCS#7 padding validation. |
| `crypto_fiat_test.lxl` | 5 | Montgomery round-trips, identity, `add`, `sub`, `mul`, `square`, and `selectznz` invariants across P-256, P-384, P-521, and Ed25519 scalar limbs. |
| `crypto_rsa_test.lxl` | 9 | RFC 8017 & Go `crypto/rsa` PKCS#1 v1.5 and RSA-PSS sign/verify vectors; Wycheproof-style invalid padding, Bleichenbacher-style malformed DigestInfo, wrong salt/hash, short-key (< 2048-bit), and modulus-overflow rejections; CRT signing + verification check. |
| `crypto_ecc_test.lxl` | 51 | RFC 7748 X25519 (including 1,000-iteration ladder and all-zero low-order point rejection); RFC 8032 Ed25519 official vectors + malleability (`S >= L`), non-canonical point, and wrong-length rejections; NIST P-256, P-384, P-521 ECDH & ECDSA (off-curve, infinity, non-canonical coordinates, `r=0`/`s=0`/`r>=N`/`s>=N`, non-minimal DER signatures). |
| `crypto_pq_test.lxl` | 13 | FIPS 202 SHA3-256/384/512 and SHAKE128/256 KATs (empty, `"abc"`, 56-byte, 300-byte multi-rate streaming); Go 1.27 FIPS 140-3 ML-KEM-768 CAST (`ek` hash, `K`, and implicit-rejection `Kr`); ML-KEM-1024 KATs, round-trips, ciphertext-tamper implicit rejection, unreduced-coefficient (`>= 3329`) rejection, and invalid-length checks. |
| `crypto_basic.lxl`, `crypto_modern.lxl` | 52 | High-level `crypto` API, PBKDF2 on task blocking pool, CSPRNG, hex/base64, `constantTimeEq`. |
| `quic_crypto_keys.lxl`, `quic_crypto_packets.lxl` | 48 | RFC 9001 Appendix A exact QUIC v1 Initial/Handshake/1-RTT key derivation, AEAD packet protection, header protection, and key-phase updates. |

### 4.2 ASN.1, PEM, and X.509 Parsing & Validation (3 files, 58 checks)

| Test file | Checks | What is verified |
|---|---:|---|
| `asn1_pem_test.lxl` | 11 | Ported Go `encoding/asn1` and `encoding/pem` edge cases: non-minimal DER lengths, indefinite lengths, non-canonical integers, bad BIT STRING unused-bit counts, invalid OIDs / UTCTime / GeneralizedTime, trailing garbage, and linear-time rejection of unclosed PEM blocks. |
| `x509_test.lxl` | 34 | Certificate & PKCS#1/SEC1/PKCS#8 key parsing, chain building, validity windows, BasicConstraints, `maxPathLen`, KeyUsage, EKU, SAN DNS/wildcard/IP matching, permitted/excluded NameConstraints (including intermediate CA SANs), v3 root & EE constraints, SHA-1/MD5 rejection. |
| `x509_go_test.lxl` | 14 | Direct ports of Go `crypto/x509` tricky fixtures: intermediate chains, unknown critical extensions, IPv4-mapped IPv6 rejection in SANs and NameConstraints, exact RFC 6125 wildcard boundaries, PKCS#8 trailing bytes, key-algorithm mismatches. |

### 4.3 TLS State Machine & Adversarial Negative Tests (1 file, 35 scenarios)

`tls_msg_test.lxl` exercises the sans-I/O engine directly with positive handshakes (TLS 1.3 default `X25519MLKEM768`, `SecP256r1MLKEM768`, `SecP384r1MLKEM1024`, pure `MLKEM1024`, PQ HRR, classical 1-RTT fallback, TLS 1.2 ignoring PQ groups, QUIC-TLS PQ, TLS 1.3 `KeyUpdate`, HRR + middlebox CCS, byte-by-byte TCP & QUIC delivery) and **20 adversarial/negative scenarios**:

- AEAD ciphertext/tag tamper (`ALERT_BAD_RECORD_MAC`)
- ML-KEM ciphertext bit-flip in `ServerHello` (implicit rejection -> `ALERT_BAD_RECORD_MAC`)
- Unreduced ML-KEM encapsulation key (`coeff >= 3329`) and truncated PQ key share (`ALERT_ILLEGAL_PARAMETER`)
- Plaintext handshake coalescing across encryption key transition
- TLS 1.2 ServerHello downgrade-canary detection
- Post-handshake CCS rejection
- QUIC `KeyUpdate` rejection (forbidden in QUIC-TLS)
- Pre-handshake `writeApp` rejection
- TLS 1.2 outer record-type AAD tampering (`ALERT_BAD_RECORD_MAC`)
- Server-side mTLS fail-closed when `insecureSkipVerify` is set with `requireClientCert`
- HRR `ClientHello2` `session_id` mismatch
- Duplicate `key_share` group rejection
- CCS interleaved inside a fragmented handshake message (RFC 8446 §5.1)
- Trailing-dot SNI rejection on server (RFC 6066 §3)
- Bad TLS 1.3 outer record version
- TLS 1.3 `KeyUpdate` flood DoS limit
- Unexpected warning alert rejection
- Corrupted TLS 1.2 `ServerKeyExchange` signature
- QUIC early-data and `NewSessionTicket` handling

### 4.4 Third-Party Interoperability & Integration (12 files, 116 checks + 47-case Go Matrix)

- **OpenSSL 3 live interoperability** (checked on every test run when the `openssl` CLI is installed):
  - `tls_openssl.lxl`, `tls_verify.lxl`, `tls_alpn.lxl`, `tls_endpoint.lxl`, `tls_memory.lxl`, `tls_tasks.lxl` (200 concurrent tasks, slow handshakes, deadlines, cancellation, `detach`), `http_tls.lxl`, `http_h2_tls.lxl`, `http_server_tls.lxl`, `openai_tls.lxl`, `quic_tls_handshake.lxl`, `quic_handshake_live.lxl`.
- **Go 1.27 `crypto/tls` cross-interop matrices (47/47 general + 15/15 post-quantum passed, 2026-12-07):**
  - General matrix (47/47): bidirectional (**Lexell client ↔ Go server** and **Go client ↔ Lexell server**) across TLS 1.2 and TLS 1.3: RSA-2048/4096, ECDSA P-256/P-384/P-521, Ed25519, mTLS (valid, missing, untrusted client cert), ALPN negotiation and mismatch, SNI (standard, trailing dot, IP literal), `HelloRetryRequest`, `KeyUpdate`, 131 KiB bidirectional transfers, multi-record (>16 KiB) certificate chains, `close_notify`, and version-mismatch rejection.
  - Post-quantum matrix (15/15): bidirectional across `X25519MLKEM768` (1-RTT default), `SecP256r1MLKEM768`, `SecP384r1MLKEM1024`, pure `MLKEM1024` (both direct and via `HelloRetryRequest`), classical `X25519` / `P-256` / `P-384` fallback, and TLS 1.2 classical negotiation.
  - Live HTTP/3 QUIC v1 test (`quic_handshake_live.lxl`): verified against `curl --http3-only` (ngtcp2/nghttp3).
- **Windows x64 (`--target win64`) verification:**
  - Pure-Lexell crypto, ASN.1, X.509, and in-memory TLS tests compile to native PE32+ and pass under Wine with zero OpenSSL DLLs installed (`lexell/tests/run_win.py`).

### 4.5 Project Wycheproof v1 Suite (`tools/wycheproof.lxl`)

[tools/wycheproof.lxl](../tools/wycheproof.lxl) is a standalone pure-Lexell runner over C2SP's independent **Project Wycheproof v1** test vector corpus (`/home/chris/Work/ref/wycheproof/testvectors_v1`, or `--dir PATH`). Verified on 8 December 2026 under `LXL_CHECK=1`:

- **Native backend (`--native -O`, full run):** **109 files, 23,306 checks passed, 0 failed** (`323` `"acceptable"` accepted, `1,413` `"acceptable"` rejected, `7,285` unsupported parameter/hash variants cleanly rejected or skipped).
- **C backend (`--c`, `--fast` skipping 1 PBKDF2 `> 200k` iteration case):** **109 files, 23,305 checks passed, 0 failed**.

| Family | Files | Passed | Failed | Notes on `acceptable` / `unsupported` |
|---|---:|---:|---:|---|
| AES-GCM (`aes_gcm_test.json`, HW + SW) | 1 | 266 | 0 | Both `newAesGcm` (AES-NI + PCLMULQDQ) and `newAesGcmSoftware` (Pornin GHASH) pass; `183` unsupported (AES-192, non-96-bit IV, or `<128`-bit tag) rejected cleanly |
| ChaCha20-Poly1305 | 1 | 316 | 0 | Valid seal/open + sentinel untouched on failure; `9` non-96-bit IVs rejected |
| AES-CBC PKCS#5/7 | 1 | 216 | 0 | 128/192/256-bit constant-time padding validation |
| HMAC / HKDF / PBKDF2 (`SHA-1`/`256`/`384`/`512`) | 12 | 1,271 | 0 | Includes full 16.7M-iteration PBKDF2-HMAC-SHA1 case |
| X25519 | 1 | 518 | 0 | `223` acceptable ok, `31` rejected (all-zero / low-order shared secrets refused per RFC 7748) |
| Ed25519 | 1 | 210 | 0 | `29` acceptable ok (`SmallOrderPublicKey`/`MixedOrderPublicKey`) |
| ECDH (P-256 / P-384 / P-521) | 9 | 6,956 | 0 | Raw `ecpoint`, ASN.1 SPKI DER, and PEM (`parsePrivateKeyPem`); `9` acceptable ok (compressed), `1,370` rejected (`InvalidAsn` / modified curve params) |
| ECDSA (P-256 / P-384 / P-521, DER & P1363) | 22 | 7,212 | 0 | SHA-256/384/512 and SHA3-256/384/512; `2,440` unsupported (SHAKE128/SHAKE256) |
| RSA PKCS#1 v1.5 Verify (2048–8192 bit) | 24 | 3,106 | 0 | `12` acceptable rejected (`MissingNull` DigestInfo strictly refused per RFC 8017); `3,096` unsupported (SHA-224 / SHA-3 / truncated SHA-512) |
| RSA PKCS#1 Sign-Gen (1024–4096 bit + PKCS#8) | 5 | 134 | 0 | Parses `privateKeyPkcs8` via `x509.parsePkcs8Private` + deterministic signature match; `24` unsupported (SHA-224) |
| RSA-PSS Verify (2048–4096 bit) | 26 | 1,964 | 0 | `SHA-1`/`256`/`384`/`512` where `mgfSha == sha`; `1,533` unsupported (mismatched MGF hashes, SHAKE, SHA-512/224/256) |
| ML-KEM-768 & ML-KEM-1024 | 6 | 1,137 | 0 | Seed keygen, encapsulation key modulus-overflow rejection, encaps & decaps |

### 4.6 Trail of Bits `x509-limbo` Suite (`tools/x509_limbo.lxl`)

[tools/x509_limbo.lxl](../tools/x509_limbo.lxl) is a standalone pure-Lexell runner for C2SP / Trail of Bits' **x509-limbo** RFC 5280 & WebPKI certificate chain validation suite (`/home/chris/Work/ref/x509-limbo/limbo.json`, or `--path PATH`). Verified on 8 December 2026 under `LXL_CHECK=1` on both `--native -O` and `--c` backends (identical results on both):

- **Evaluated: `9,763` (`9,726` conformant / `99.62%`, `false_accept=33`, `false_reject=4`, `skipped=44`)**
- Skipped (`44` total): `has-crl` (`22`, no CRL support), `validation_kind != SERVER` (`10`, RFC 822 email tests), `has-mldsa` (`6`, no ML-DSA certs yet), `max-chain-depth` (`5`), `has_key_usage != digitalSignature` / unsupported EKU (`1`).

| Namespace | Conformant | False Accept | False Reject | Skipped | Notes |
|---|---:|---:|---:|---:|---|
| `bettertls` | 9,572 | 0 | 0 | 0 | Full NameConstraints & path-building matrix |
| `pathological` | 10 | 0 | 0 | 1 | Includes quadratic NameConstraints DoS checks (`nc-dos-1`, `nc-dos-2`) |
| `cve` | 3 | 0 | 0 | 0 | `CVE-2024-0567`, `CVE-2025-61727` variants |
| `online` | 14 | 0 | 0 | 0 | |
| `invalid` | 1 | 0 | 0 | 0 | |
| `pathlen` | 7 | 0 | 1 | 5 | `validation-ignores-pathlen-in-leaf` rejected because leaf has `keyCertSign`-only KU without `digitalSignature` |
| `rfc5280` | 84 | 12 | 3 | 10 | Remaining acceptances are missing AKI/SKI (`6`), serial format (`2`), `PolicyConstraints` (`1`), non-critical BC on root (`1`), and Go-aligned leading-dot NC / non-critical NC / underscore DNS (`3` total across sections) |
| `webpki` | 35 | 21 | 0 | 0 | Remaining acceptances are strict CABF checks omitted by Go-style validators: root AKI fields (`5`), CN-vs-SAN byte equality (`9`), pedantic WebPKI EKU rules (`4`), public-suffix wildcards (`2`), critical SAN with non-empty Subject (`1`) |

### 4.7 Concrete Bugs Caught and Fixed During Hardening

Testing against Go's stdlib test suite, live cross-interop, and `x509-limbo` caught real protocol, parser, and chain-validation bugs, including:

1. **Multi-record handshake chunking (`tls_msg.lxl`):** Handshake messages larger than `MAX_PLAINTEXT` (16 KiB) — such as large multi-certificate chains — initially failed to fragment across TLS records; caught by the Go client `srv_hugechain` interop test and fixed in `emitHandshake`.
2. **Trailing-dot SNI handling (`tls.lxl`, `tls_msg.lxl`):** Trailing dots in hostnames were sent verbatim in SNI and rejected by Go's TLS server with `decode_error`; fixed to strip trailing dots on the client and reject them on the server per RFC 6066 §3.
3. **IPv4-mapped IPv6 addresses in X.509 (`x509.lxl`):** Caught by porting Go's `TestIPv4MappedIPsParse`; now explicitly rejected in both SAN `iPAddress` and `NameConstraints`.
4. **Unclosed PEM scanning (`asn1.lxl`):** `pemDecodeAll` could perform unnecessary scanning on inputs missing a `-----END ` marker; fixed to break in linear time.
5. **HRR & TLS 1.3 strictness (`tls_msg.lxl`):** Second-pass internal audit caught HRR `s.ver = VER_TLS13` tracking (needed so middlebox CCS after HRR is accepted), advertising PKCS#1 SHA-256/384/512 for TLS 1.3 certificate chains (while keeping `CertificateVerify` strictly PSS-only), RFC 8446 §5.1 CCS/AppData non-interleaving during fragmented handshake messages, and Windows `ROOT` store retry fail-closed handling.
6. **X.509 intermediate NameConstraints, key-strength floor, and DoS cap (`x509.lxl`, caught by `x509-limbo`):**
   - Intermediate CA SANs were not checked against ancestor CA `NameConstraints`; fixed to constrain all non-self-issued intermediates (`j > 0`) per RFC 5280 §6.1.4(b), with a `MAX_NC_CHECKS` (`250,000`) comparison cap to block quadratic SAN×NC DoS bombs.
   - Enforced the `>= 2048`-bit (and `% 8 == 0`) RSA / supported-key check in `checkValidity` (leaf + CA certs), rejected non-critical SAN with empty Subject, rejected malformed/empty `AuthorityInfoAccess`, rejected `NameConstraints` and `keyCertSign` on end-entity certs, required `BasicConstraints CA:TRUE` on v3 trust anchors, and rejected `CA:TRUE` non-root leaves under `EKU_SERVER_AUTH` / `EKU_CLIENT_AUTH`.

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

1. **No independent third-party audit yet.** All reviews so far have been internal, assisted by Go's test suites and OpenSSL/Go cross-interop.
2. **Software AES fallback uses lookup tables (non-AES-NI CPUs only).** On x86-64 CPUs with AES-NI + PCLMULQDQ, AES-128/256-GCM and QUIC AES header protection execute in constant-time hardware instructions (`aesenc` / `pclmulqdq`), and TLS automatically prefers `ChaCha20-Poly1305` when hardware AES-NI is absent. On CPUs without AES-NI that explicitly negotiate AES-GCM or call AES-CBC, the pure-Lexell software fallback still uses S-box/T-table lookups (`AES_TE0`/`AES_TD0`) rather than bitsliced constant-time AES. (GHASH, ChaCha20, Poly1305, X25519, Ed25519, NIST ECC field ops via Fiat-Crypto, ML-KEM, and RSA `bigmod` avoid secret-indexed lookup tables.)
3. **Compiler constant-time preservation is not formally verified.** Constant-time routines in `crypto_fiat.lxl`, `crypto_ecc.lxl`, `crypto_pq.lxl`, `crypto_rsa.lxl`, and `crypto_sym.lxl` are written using branchless masks and fixed loops ported from Go, but the `lxlc` optimizer and codegen have not been audited with `ct-verif` or statistical timing tests (`dudect`) in CI.
4. **No compiler-barrier memory zeroization yet.** Ephemeral private keys and session secrets are released via normal ownership drops; Lexell does not yet expose a dead-store-elimination-proof `volatile` zeroize primitive (`explicit_bzero` / `SecureZeroMemory`) on drop.
5. **Features intentionally omitted or not yet implemented:**
   - **Revocation:** No CRL checking, OCSP, or OCSP stapling (matches the default behavior of Go's `crypto/tls` and OpenSSL unless explicitly enabled).
   - **Session resumption & 0-RTT:** Every handshake is a full handshake; TLS 1.3 PSK / session tickets, TLS 1.2 session IDs, and 0-RTT early data are not implemented.
   - **Post-quantum signatures:** `ML-DSA` (FIPS 204) for X.509 certificates and TLS 1.3 `CertificateVerify` is not implemented yet (key exchange is PQ-ready via ML-KEM-768/1024; authentication is still classical RSA/ECDSA/Ed25519).
   - **Server-side SNI certificate dispatch:** A server `Context` serves one certificate chain (no per-SNI callback yet).
   - **No FIPS 140-3 certification.**

---

## 7. Planned Hardening Milestones

1. **Bitsliced software AES fallback** for non-AES-NI CPUs that explicitly use AES-CBC or AES-GCM.
2. **Explicit memory zeroization (`crypto.zeroize`)** backed by a compiler-opaque runtime barrier on drop for secret key buffers and TLS key schedules.
3. **External test suites and continuous fuzzing:** Wycheproof v1 (`23,306` checks via [tools/wycheproof.lxl](../tools/wycheproof.lxl)) and `x509-limbo` (`9,763` evaluated / `9,726` conformant via [tools/x509_limbo.lxl](../tools/x509_limbo.lxl)) are implemented; remaining items are BoringSSL's `BoGo` TLS test runner in CI and coverage-guided `libFuzzer` over `asn1.lxl`, `x509.lxl`, and `tls_msg.lxl` via the C backend.
4. **Post-quantum signatures (`ML-DSA-44/65/87`, FIPS 204)** in `crypto_pq.lxl`, `x509.lxl`, and TLS 1.3 `CertificateVerify`.
