# LexPlex Hybrid Post-Quantum Cryptography & Multi-Team Enterprise DX Specification

**Target Subsystems:** `lexell/lib/crypto_pq.lxl`, `lexell/lib/crypto_hybrid.lxl`, `lexell/lib/lexkernel.lxl`, `lexell/cmd/lexctl.lxl`, `lexell/kernel-poc/user/lexplex*.lxl`, `lexell/kernel-poc/user/lexdb_repl_net.lxl`, `lexell/kernel-poc/kernel/tcb.lxl`, `lexell/kernel-poc/kernel/net.lxl`, `lexell/kernel-poc/kernel/syscall.lxl`, `lexell/kernel-poc/kernel/syscall_net.lxl`
**Terminology Note:** The cluster platform is **`LexPlex`**, the WLM-aware L4 ingress router is **`LexIngress`**, the hypervisor is **`LexVM`**, and the zero-copy cross-VM memory channel is **`LexLink`**. Use `lexplex_*` for all Prometheus metrics, config schemas, and module names, and `cluster` (not `cell`) for the 3–16 server unit.
**Ring-0 LOC Impact:** `~75` Ring-0 LOC total (`0` lines of Ring-0 cryptography; all PQC lattice math runs in Ring-3 `lexplex` and `lexell/lib/`). Total Ring-0 LOC must remain strictly `< 37,000` (revised ceiling).

---

## 1. Architectural Objectives

1. **CNSA 2.0 & NIST IR 8547 Readiness (Zero Classical-Only Debt):**
   * Upgrade `LexPlex` roots of trust, live kernel hot-swap ELF signatures (`SYS_LEXELL_KEXEC_CORE`), `NodeCert`s, `TeamGrant`s, and `:9442` control plane auth from bare `Ed25519` to crypto-agile **Hybrid Post-Quantum Signatures (`Ed25519 + ML-DSA-87`)** and **Hybrid Key Encapsulation (`X25519 + ML-KEM-1024`)**, with a single config switch (`crypto_profile: cnsa2-strict`) to enforce pure CNSA 2.0 (`ML-DSA-87` + `ML-KEM-1024` + `SHA-384` + `AES-256-GCM`).
   * Keep sub-MTU high-frequency data and gossip paths (`16 B` `LexWire` header, `10 ms` UDP `:9441` WLM gossip, and `8–13 us` `LexLink` shared-memory channels) strictly on **256-bit quantum-safe symmetric keys** derived from the `ML-KEM-1024` Raft control channel—zero lattice signature overhead on packet hot paths.
2. **Multi-Team Enterprise Delegation ("Team Enclaves"):**
   * Let Central IT own bare-metal nodes, Ring-0 kernel rollouts, `LexVFIO` drivers, and capacity budgets while semi-trusted application teams (`payments`, `checkout`, `risk`, etc.) deploy Go, Node.js, PostgreSQL, and native Lexell workloads autonomously via `lex.yaml` + `lexctl up` in `4 ms`.
   * Enforce team boundaries in Ring 0 (`teamId` + `allowedTeamsMask` O(1) VIP bitmask checks) without sidecars, `iptables`, or central OIDC bottlenecks.

---

## 2. Milestone 1 — Part A: FIPS 204 `ML-DSA` & Hybrid PQC (Gate 61, `0` Ring-0 LOC)

### 2.1 Pure-Lexell SIMD `ML-DSA-65` & `ML-DSA-87` (`lexell/lib/crypto_pq.lxl`)

`lexell/lib/crypto_pq.lxl` already implements FIPS 202 (`SHA-3`, `SHAKE128`, `SHAKE256` via `KeccakSponge`) and SIMD-accelerated (`VI32 = vector[i32]`) FIPS 203 (`ML-KEM-768` and `ML-KEM-1024`). Extend `crypto_pq.lxl` (native `lxlc -O`, zero FFI) with **FIPS 204 (`ML-DSA-65` and `ML-DSA-87`)**:

* **Lattice Parameters (`q = 8380417`, `n = 256`):**
  * Reuse vector modular arithmetic (`VI32` 8-lane i32 Montgomery reduction mod $q = 8380417$, 256-point NTT / inverse NTT with $q^{-1} \equiv 58728449 \pmod{2^{32}}$).
  * **`ML-DSA-65` (NIST Category 3):** $(k, \ell) = (6, 5)$, $\eta = 4$, $\tau = 49$, $\beta = 196$, $\gamma_1 = 2^{19}$, $\gamma_2 = (q - 1)/32$, $\omega = 55$. Sizes: `pk = 1,952 B`, `sk = 4,032 B`, `sig = 3,309 B`.
  * **`ML-DSA-87` (CNSA 2.0 / NIST Category 5):** $(k, \ell) = (8, 7)$, $\eta = 2$, $\tau = 60$, $\beta = 120$, $\gamma_1 = 2^{19}$, $\gamma_2 = (q - 1)/32$, $\omega = 75$. Sizes: `pk = 2,592 B`, `sk = 4,896 B`, `sig = 4,627 B`.
* **Required Public API in `crypto_pq.lxl`:**
  * `mldsa65Keygen(seed32: &[byte])` -> `pk` (`1,952 B`), `sk` (`4,032 B`)
  * `mldsa65Sign(sk: &[byte], msg: &[byte], ctx: &[byte])` -> `Result` of `3,309 B` (hedged deterministic/randomized internal `rnd` per FIPS 204 §5.2; plus deterministic `mldsa65SignInternal`/`mldsa65SignDeterministic` helper for KAT validation)
  * `mldsa65Verify(pk: &[byte], msg: &[byte], sig: &[byte], ctx: &[byte]): bool`
  * `mldsa87Keygen(seed32: &[byte])` -> `pk` (`2,592 B`), `sk` (`4,896 B`)
  * `mldsa87Sign(sk: &[byte], msg: &[byte], ctx: &[byte])` -> `Result` of `4,627 B`
  * `mldsa87Verify(pk: &[byte], msg: &[byte], sig: &[byte], ctx: &[byte]): bool`
* **Constant-Time Discipline:** Rejection-sampling norms ($\|z\|_\infty < \gamma_1 - \beta$, $\|r_0\|_\infty < \gamma_2 - \beta$), `Power2Round`, `Decompose`, `MakeHint`, and `UseHint` MUST avoid secret-dependent branches on secret vector coefficients before rejection check completion. Validate against official NIST ACVP FIPS 204 KAT vectors in `lexell/tests/crypto_pq_mldsa_test.lxl`.

### 2.2 Versioned Crypto-Agile Envelope (`lexell/lib/crypto_hybrid.lxl`)

Create `lexell/lib/crypto_hybrid.lxl` defining explicit 1-byte suite identifiers so keys, certs, and detached `.sig` files are self-describing and upgradeable:

| Suite Byte | Name | Public Key Bytes | Signature / KEM Bytes | Verification Rule & Policy |
| :--- | :--- | :--- | :--- | :--- |
| `0x01` | `ED25519_LEGACY` | `1 + 32 = 33 B` | `1 + 64 = 65 B` | **Unconditionally rejected** in `LexPlex` (no legacy fallback profile; classical-only debt disallowed). |
| `0x02` | `HYBRID_DSA65` | `1 + 32 + 1952 = 1,985 B` | `1 + 64 + 3309 = 3,374 B` | **Both** `Ed25519` AND `ML-DSA-65` must verify over domain-separated transcript (`hybrid-pqc` only). |
| `0x03` | `HYBRID_DSA87` | `1 + 32 + 2592 = 2,625 B` | `1 + 64 + 4627 = 4,692 B` | **Mandatory default (`hybrid-pqc`)**: **Both** `Ed25519` AND `ML-DSA-87` must verify. |
| `0x04` | `CNSA2_MLDSA87` | `1 + 2592 = 2,593 B` | `1 + 4627 = 4,628 B` | Pure `ML-DSA-87` + `SHA-384` pre-hash/transcript (`cnsa2-strict` exclusive mode). |
| `0x11` | `HYBRID_KEM1024` | `1 + 32 + 1568 = 1,601 B` | `1 + 32 + 1568 = 1,601 B` | `SHAKE256("LEXPLEX-KEM-V1" \|\| ss_mlkem1024 \|\| ss_x25519 \|\| pk_s \|\| ct)` -> 32-byte session key. |
| `0x12` | `CNSA2_MLKEM1024` | `1 + 1568 = 1,569 B` | `1 + 1568 = 1,569 B` | Pure `ML-KEM-1024` (`cnsa2-strict` exclusive mode). |

* **Domain Separation:** Always bind FIPS 204 `ctx` (`<= 255` bytes) to the exact purpose so signatures are never cross-protocol replayable:
  * `"lexplex.kernel.v1"` for `SYS_LEXELL_KEXEC_CORE` kernel ELF binaries.
  * `"lexplex.nodecert.v1"` for Raft peer node identity certificates.
  * `"lexplex.teamgrant.v1"` for IT-to-Team capability grants.
  * `"lexplex.api.v1"` for `:9442` control API request signatures.

### 2.3 Upgrading `LexPlex` Channels by Tier

1. **Kernel Canary Hot-Swap (`user/lexplex_conf.lxl` & `lexplex_api.lxl`):**
   * Sign `SHA-384(kernel.elf)` with `HYBRID_DSA87` (`4,692 B`) or `CNSA2_MLDSA87` (`4,628 B`).
   * Before invoking `SYS_LEXELL_KEXEC_CORE`, `verifySignedElf` verifies against `operator_root.pub` enforcing the configured `crypto_profile` (`hybrid-pqc` mandatory default, or `cnsa2-strict` — zero legacy Ed25519 fallback).
2. **Raft `:9440` Peer Transport (`user/lexdb_repl_net.lxl`):**
   * Upgrade `authClientTcp` / `authServerTcp` to perform a mutual `HYBRID_DSA87` (or `CNSA2_MLDSA87`) `NodeCert` signature over an ephemeral **`HYBRID_KEM1024` (`X25519 + ML-KEM-1024`)** handshake (or pure `ML-KEM-1024` in `cnsa2-strict`).
   * Encrypt all subsequent Raft 24-byte frames, WAL entries, CoW snapshots, and encrypted team secrets over TCP `:9440` using 256-bit authenticated encryption (`AES-256-GCM`, with deterministic per-direction 12-byte counter nonces).
3. **Control HTTP API `:9442` Session Tokens (`user/lexplex_api.lxl`):**
   * Support direct `X-Lex-Signature` (`HYBRID_DSA87` / `HYBRID_DSA65` / `CNSA2_MLDSA87` base64 or hex header) **and** `POST /auth/session` where `lexctl` signs one challenge and receives a 5-minute `HMAC-SHA-384` session token (`X-Lex-Session`).
4. **East-West UDP Gossip (`:9441`) & `LexCAS` Integrity:**
   * Raft leader distributes a rotating hourly 256-bit group key over the encrypted Raft channel, and a new one when a member is removed; every `10 ms` each node sends its gossip sealed with `AES-256-GCM` under a key of its own derived from it (`116 B` to `:9442`/udp, replays refused; `LEXPLEX_CONTROL_ENCRYPTION.md`).
   * Use `sha384` chunk addressing as the mandatory default in `user/lexcas.lxl` (`"hash_alg": "sha384"`).

---

## 3. Milestone 2 — Part B: Multi-Team Enterprise Isolation ("Team Enclaves", Gate 62a)

### 3.1 `TeamGrant` Certificate Schema (Raft `TREE_TEAMS`)

Central IT holds `operator_root` offline/HSM and signs `TeamGrant` records committed into Raft `TREE_TEAMS` (`key = teamName`, e.g., `"payments"`):

* `version: u8`, `teamId: u16` (`1..63`, `0` reserved for Central IT / system daemons), `teamName: str`, `teamPubKey: []byte` (`HYBRID_DSA87` / `CNSA2_MLDSA87`), `issuedAtUnix: i64`, `expiresAtUnix: i64`, `revokedGen: u64`, `maxMemoryPages: u64`, `maxReplicasTotal: u16`, `maxTasksPerService: u16`, `maxQosClass: u8`, `slaDiskSlotBudgetPct: u8`, `uidBase: u32`, `allowedIngressPorts: []u16` (allowed North-South ports on `LexIngress`), `allowedCrossTeamEgress: []str` (allowed `<svc>.<otherteam>.lex`), `operatorSig: []byte` (`ctx = "lexplex.teamgrant.v1"`).

### 3.2 Lock-Free Ring-0 Team Fencing (`~75` Ring-0 LOC)

1. **`ServiceCtx` Team Tag (`kernel/tcb.lxl` & `kernel/syscall.lxl`):**
   * Add `teamId: u16` (and `padTeam: u16`) to `ServiceCtx` (fits in existing order-3 `32 KiB` `serviceCtxPhys` slab; `CoreLocal` size unchanged).
   * Populate `sctx.teamId` via `handleSetServiceCtx` (`SVC_CTX_EXT_MAGIC` `ext[34..36]`), inherited across `fork()`/`clone()`, immutable once `CAP_NET_PRIV` / caps are dropped.
   * Update `tests/verify_abi.py` `_Static_assert`s.
2. **O(1) East-West VIP ACL Bitmask (`kernel/net.lxl` & `kernel/syscall_net.lxl`):**
   * Add `ownerTeamId: u16` and `allowedTeamsMask: u64` to `VipRouteEntry` (`48 B`, bump `vipTablePhys` from order-4 `64 KiB` to order-5 `128 KiB`).
   * Default `visibility: private` sets `allowedTeamsMask = (u64(1) << 0) | (u64(1) << T)`; explicit `visibility: ["checkout", "risk"]` (validated against consumer `TeamGrant.allowedCrossTeamEgress`) sets bit `C`. Fail-closed unconditionally (no `allowedTeamsMask == 0` open bypass).
   * On `sysConnect` / `sysSendTo` to `100.64.0.0/10` VIPs, Ring 0 unconditionally checks:
     `if (route.allowedTeamsMask & (u64(1) << callerTeamId)) == 0 { return -EACCES }`
   * Reject raw non-VIP east-west connections from tenant tasks (`teamId != 0` or `serviceId != 0`) to host management ports (`9440..9442`) or underlay `wirePort`s (`30000..39999`).
3. **Safe Cross-Team `LexCAS` RAM Sharing & Team Secrets:**
   * Keep `/var/lexcas/chunks` content-addressed globally so teams share read-only `glibc`/Go/Node/Postgres physical pages via `GRANT_MODE_SHARE_RO` (`<= 700 KiB` incremental RSS per container).
   * Store per-team secrets encrypted under a Raft-replicated team key derived from `ML-KEM-1024`, mounted into `/run/team-secrets` (`tmpfs`, mode `0400`, owned by `uidBase + svcIdx`).

### 3.3 Scoped DNS (`<service>.<team>.lex`) in `user/lexplex_dns.lxl`

* Key Raft `TREE_SERVICES` by `"<team>/<service>"` (keeping bare `"<service>"` compatible with default system team `0`).
* Embedded UDP `:53` responder answers `<service>.<team>.lex` and `<service>.<team>.svc.lex` with the service's `100.64.0.x` VIP.
* Container spawn writes `search <team>.lex svc.lex\nnameserver 10.42.0.11\n` into the container's `/etc/resolv.conf`.

---

## 4. Milestone 3 — Part C: Developer & Operator UX (Gate 62b)

### 4.1 Native Kernel SDK (`lexell/lib/lexkernel.lxl`) & `lexrun`

* Provide ownership-safe Lexell stdlib module wrapping syscalls `450..475` with automatic POSIX fallback on Linux/macOS (detected via `/proc/lexkernel`):
  * `setEnclave(qos, deadlineUs)`, `dropCaps(mask)`, `Ring.open(flags)` (`readVerifiedBlock`, `sendVerifiedFilePage`), `Grant.shareReadOnly(targetPid, pageAlignedBuf)`, `LexLink.connect(channelId)` (zero-copy `8–13 us` `LexLink` inter-LexVM channel).
* Ship `lexrun` guest CLI applet (`lexrun --qos latency-sla --mem 512M --drop-caps -- /usr/bin/node app.js`).

### 4.2 Unified `lex.yaml` & `lexctl` CLI (`lexell/cmd/lexctl.lxl`)

Native Lexell CLI using `lib/cli.lxl`, `lib/yaml.lxl`, `lib/tui.lxl`, `lib/crypto_hybrid.lxl`, and `user/lexcas.lxl`:

* **App Team Commands (signed with `~/.lex/<team>.key` or `$LEX_TEAM_KEY`):**
  * `lexctl up [-f lex.yaml]` — Local `64 KiB` chunking, `:9442/cas/missing` delta upload, `TeamGrant` quota validation, rollout commit.
  * `lexctl import oci <image-dir-or-tar> -o ./rootfs/<name>` — Unpacks OCI tarballs into `LexCAS`-ready rootfs trees.
  * `lexctl status` / `lexctl top` — Scoped TUI showing only caller team's services, VIPs, WLM P50/P99, replica health, and `TeamGrant` quota consumption.
  * `lexctl logs <service> [-f]` — Streams per-service 256 KiB ring-buffered stdout/stderr + scoped RFC 5424 Syslog events (`403` + `AUTH_REJECT` on cross-team query).
  * `lexctl exec <service> -- <cmd...>` — Spawns command inside target service's `ServiceCtx` bridged via `/dev/ptmx`.
  * `lexctl secret set <KEY> <VALUE>` / `lexctl rollback <service>` / `lexctl quota`.
* **Central IT Admin Commands (signed with `operator_root.key`):**
  * `lexctl admin keygen --profile hybrid-pqc|cnsa2-strict`
  * `lexctl admin grant issue -f <grant.yaml>` / `lexctl admin grant revoke <team>`
  * `lexctl admin nodes` / `lexctl admin drain <node>` / `lexctl admin undrain <node>`
  * `lexctl admin mesh on|off <node>` / `lexctl admin control status|require|allow-clear|off <node>|on <node>` (encryption, [LEXPLEX.md](LEXPLEX.md))
  * `lexctl admin kernel sign <elf>` & `lexctl admin kernel rollout <elf>`

---

## 5. Verification Gates

1. **Gate 61 (FIPS 204 `ML-DSA` & Hybrid PQC Handshake Gate):**
   * Official NIST ACVP FIPS 204 KAT vectors pass for `ML-DSA-65` and `ML-DSA-87` under `lxlc -O` and `LXL_CHECK=1` (`0` leaks).
   * Live 3-node `LexPlex` Raft `:9440` boots over `HYBRID_DSA87` + `HYBRID_KEM1024` + `AES-256-GCM` encrypted transport.
   * Tampering with either the `Ed25519` half **or** the `ML-DSA-87` half of a signed `kernel_v2.elf` or API request rejects the payload (`401`/`403` + `MSGID=AUTH_REJECT`).
   * `--crypto-profile=cnsa2-strict` rejects `0x01` (`Ed25519`-only) and enforces `ML-DSA-87` + `ML-KEM-1024` + `SHA-384` + `AES-256-GCM`.
2. **Gate 62 (Multi-Team Enclave & `lexctl` UX Gate):**
   * Two independent teams (`payments` `teamId = 1`, `checkout` `teamId = 2`) provisioned with `HYBRID_DSA87`-signed `TeamGrant`s.
   * Go service + PostgreSQL in `payments` (`ledger-db.payments.lex`, `visibility: private`; `authorizer.payments.lex`, `visibility: ["checkout"]`) and Node.js service in `checkout` deployed via `lexctl up`.
   * Live in KVM:
     * `checkout` Node.js connects to `authorizer.payments.lex:8080` (`200 OK`), while `connect()` to `ledger-db.payments.lex:5432` fails immediately in Ring 0 with `-EACCES`.
     * `checkout` attempting `qos: critical`, exceeding `maxMemoryPages`, reading `payments` logs, or deploying to `*.payments.lex` is rejected with `403` + RFC 5424 Syslog audit alert.
     * Both teams share read-only `glibc`/Node/Postgres physical pages via `LexCAS` `SHARE_RO` (`<= 700 KiB` incremental RSS per extra container) with `0` leaked physical frames at teardown.
