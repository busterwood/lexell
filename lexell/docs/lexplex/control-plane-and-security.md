# Embedded Raft Control Plane, Dynamic 3..16 Scaling & Post-Quantum Security

*[← Back to LexPlex Overview](../../../LEXPLEX.md) · [LexKernel Overview](../../../LEXKERNEL.md)*

A standard Kubernetes control plane (`kube-apiserver`, `etcd`, `kube-controller-manager`, `kube-scheduler`, `kubelet`) consumes **1.2–1.5 GiB of RAM** and writes continuous lease/heartbeat WAL churn to SSDs even when nothing in your cluster has changed. Lighter alternatives like K3s or Nomad still burn `300–500 MiB` and take seconds to elect a new leader on failure.

LexPlex embeds its entire Raft consensus engine, gossip scheduler, DNS server, `LexCAS` distributor, LexWatch PQC proxy, and post-quantum signed HTTP control API inside **12 modular Lexell runtime files compiling to a `2.4 MB` binary (`16.5 MiB` live KVM max RSS)** — with **`0` idle disk writes** and **`4–8 ms` leader elections**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-raft-compare-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-raft-compare-light.svg">
  <img alt="Contrasting Kubernetes + etcd (~1.2-1.5 GiB RAM, 1,000-3,000 ms elections) and K3s/Nomad (~300-500 MiB) against LexPlex's embedded Raft control plane (16.5 MiB live KVM RSS, 4-8 ms election, 0 idle disk writes)" src="../charts/lexkernel-plex-raft-compare-light.svg">
</picture>

---

## 1. Separating Durable State (Raft) from Live Telemetry (10 ms Gossip)

LexPlex eliminates control-plane SSD wear and memory bloat through two architectural rules:

1. **Embed `lexdb_store` (`29.7K` LOC closure), not a full SQL server:** `lexplex` links LexDB's pure-Lexell copy-on-write B+tree page store (`lexdb_store.lxl`, `lexdb_page.lxl`, `lexdb_disk.lxl`, `lexdb_repl_net.lxl`) directly in-process, pinned to `QOS_CRITICAL_SYS`.
   - **Raft writes *only* declarative changes:** `nodes`, `services`, `placements`, `cas_manifests`, `vip_routes`, `secrets_meta`, and `kernel_releases`. Zero heartbeats or metrics ever enter the Raft log.
   - **Zero-stall CoW snapshot catch-up:** Joining or lagging nodes receive a pinned CoW B+tree checkpoint (`Store.hold(ckpt)`, `0` write stalls on the leader), streamed as `CRC32C`-verified 4 KiB pages into `lexplex.db.tmp` and atomically renamed before switching seamlessly to live 24-byte-header Raft WAL frames.
- **Mandatory post-quantum peer encryption & authentication:** Every Raft `:9440` link performs mutual `HYBRID_DSA87` (`Ed25519 + ML-DSA-87`) `NodeCert` authentication bound to an ephemeral `HYBRID_KEM1024` (`X25519 + ML-KEM-1024`) handshake, then encrypts all subsequent 24-byte WAL frames, CoW snapshots, and team secrets with `AES-256-GCM` (`0` plaintext frames on the wire).
- **10 ms authenticated UDP gossip (`0` disk I/O):** Every 10 ms, nodes broadcast `84 B` in-memory SWIM/UDP packets carrying node liveness, per-core `busyTscTotal` CPU load, WLM queue depths, free NVMe/VirtIO DMA slots, a monotonic key epoch, and a 16-byte truncated `HMAC-SHA-384` tag derived from a leader-rotated 256-bit `gossipMacKey` distributed over the encrypted Raft channel. Forged or legacy packets are dropped and counted in `lexplex_gossip_auth_failures_total`.

---

## 2. Dynamic `3..16`-Node `Voter` + `Learner` Membership

Why not make all 16 servers Raft voters? Because waiting on 9-of-16 network fsync round-trips slows every deployment commit and stretches election timeouts.

LexPlex uses an asymmetrical **`Voter` + `Learner` topology** via single-step `ConfChange` (`POST /cluster/nodes` / `lexplex ctl node-add`):
- **3 or 5 Raft `Voters`:** Maintain **`7–8 ms` leader elections** and sub-millisecond 2-of-3 (or 3-of-5) quorum NVMe commits.
- **Up to 11 Authenticated `Learners` (Nodes `6..16`):** Stream the exact same signed Raft state updates in real time (`0` quorum latency penalty) to drive local `VipRoutePage` tables, DNS, and container placements.
- **Automatic sub-100 ms promotion:** When an operator decommissions a voter (`lexplex ctl node-remove`), the leader automatically promotes a healthy caught-up learner to `Voter` in **`73–95 ms`** with zero dropped commits.

---

## 3. Mandatory Post-Quantum Control Plane & Fail-Closed Ring-0 Fencing

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-pqc-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-pqc-light.svg">
  <img alt="Three-tier mandatory Post-Quantum Security architecture: HYBRID_DSA87 + HYBRID_KEM1024 + AES-256-GCM on trust roots and Raft, 5-min HMAC-SHA-384 sessions and 84 B gossip tags, and zero lattice overhead on LexWire/LexLink hot paths" src="../charts/lexkernel-plex-pqc-light.svg">
</picture>

LexPlex enforces post-quantum security **by default with zero legacy opt-in**:

- **Mandatory Hybrid PQC + one-switch CNSA 2.0 (`cnsa2-strict`):** All trust roots (`operator_root`, `NodeCert`, `TeamGrant`, kernel hot-swap ELF signatures, and `:9442` API requests) use versioned envelopes defaulting to **`HYBRID_DSA87` (`0x03`, `Ed25519 + ML-DSA-87` — both halves must verify)** and **`HYBRID_KEM1024` (`0x11`, `X25519 + ML-KEM-1024`)**, with `--crypto-profile=cnsa2-strict` enforcing pure CNSA 2.0 (`CNSA2_MLDSA87` `0x04` + `CNSA2_MLKEM1024` `0x12` + `SHA-384` `LexCAS` + `AES-256-GCM`). Classical-only `0x01` Ed25519 is unconditionally rejected.
- **Encrypted client sessions:** `lexctl` and `lexplex ctl` open a session with the node (hybrid KEM, `AES-256-GCM`), check the node's certificate against the pinned cluster key (`cluster.pub`, written by `lexctl admin keygen`; never taken from the node), and sign each request for that session only. A node they cannot check gets nothing. `--clear` sends in clear, for a cluster from before this; nodes still accept clear requests. See [LEXPLEX_CONTROL_ENCRYPTION.md](../../kernel-poc/docs/LEXPLEX_CONTROL_ENCRYPTION.md).
- **Fast `POST /auth/session` tokens & `4,096`-slot replay ring:** Every `:9442` call carries either a domain-separated `X-Lex-Signature` (`ctx = "lexplex.api.v1"`, `±60 s` window + `4,096`-slot replay protection) or a 5-minute `HMAC-SHA-384` `X-Lex-Session` token (`< 200 B` header) issued after one signed challenge. Unsigned requests return `401 Unauthorized`; tampered, downgraded, or replayed requests return `403 Forbidden`, log `AUTH_REJECT` to RFC 5424 Syslog, and increment `lexplex_auth_failures_total`. A token travels in clear and carries all its key's rights, so `lexctl` does not use one. The requests of an image upload (`/cas/missing`, chunks, manifests) store data under its hash and are not recorded in the replay ring, which one large image would fill. A node that cannot get random numbers stops.
- **Fail-closed Ring-0 team & underlay fencing (`kernel/syscall_net.lxl`):** Every `VipRouteEntry` (`40 B`, order-5 `128 KiB` slab) carries an explicit `allowedTeamsMask: u64`; Ring 0 unconditionally returns `-EACCES` unless the caller's `ServiceCtx.teamId` bit is set, and rejects raw non-VIP tenant TCP/UDP traffic to the nodes' own ports (`9440..9445`, any address) and to underlay `wirePort`s (`30000..39999`) of a cluster node, this node or loopback; outside the cluster those are ordinary ports.
- **Strict typed JSON decoding:** All API payloads decode into statically typed Lexell records (`Serialize`/`Deserialize`), rejecting malformed JSON cleanly (`400 Bad Request`).

---

## 4. Trade-Offs & Boundaries

- **Control catalog is not an application database:** Application tables never live inside `lexplex.db`. Stateful applications run dedicated [LexDB](../../../LEXDB.md) or PostgreSQL 18.7 tenant instances on top of the cluster so application query load can never contend with cluster coordination.

---

## 5. Verified Live Telemetry (Gates 47, 56, 57 & 61)

- **`1,000`-run `SimNet` + `Fs.Sim` fuzz verification (Gate 47):** Randomized leader kills, asymmetric network partitions, packet drops, and torn-sector disk crashes produced **`0` split-brain commits** and **`0` B+tree CRC errors** across `1,798` CoW snapshot transfers; 3-VM live KVM election completed in **`4–8 ms`** at **`16.5 MiB` (`16,860 KiB`) live page-table max RSS** (incl. binary, `libc`, `libzstd`, PQC, and control-plane sealing).
- **Dynamic 4-VM online scaling (Gate 56):** Modular `lexplex` (`0` borrow warnings, `16.5 MiB` live KVM RSS) dynamically joined Learner Node 3 online and evicted Voter Node 2 with automatic Learner→Voter promotion in **`73–95 ms`** (`0` lost commits).
- **Mandatory Hybrid PQC, CNSA 2.0 & Ring-0 fencing audit (Gates 57 & 61):** Verified 20/20 official NIST ACVP FIPS 204 `ML-DSA-65`/`87` KATs (`LXL_CHECK=1`, `0` leaks), live 3-VM encrypted Raft (`0` plaintext frames), `84 B` `HMAC-SHA-384` gossip dropping forged packets, `POST /auth/session`, tampering either `Ed25519` or `ML-DSA-87` rejected (`403` + `AUTH_REJECT`), `0x01` legacy rejected in both profiles, `cnsa2-strict` enforcing `ML-DSA-87` + `ML-KEM-1024` + `SHA-384` `LexCAS`, and Ring-0 `-EACCES` fencing on `9440..9442` & `30000..39999`.

```bash
LXL_CHECK=1 LXL_LIB=$PWD/lexell/lib lexell/compiler/out/lxlc lexell/tests/crypto_pq_mldsa_test.lxl -O --run
python3 lexell/kernel-poc/tests/test_lexplex_3node.py
```

*Next: [Blast-Radius Cluster Sizing & Horizontal Multi-Cluster Scaling →](blast-radius-clusters.md)*
