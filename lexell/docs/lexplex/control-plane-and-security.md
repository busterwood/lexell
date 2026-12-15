# Embedded Raft Control Plane, Dynamic 3..16 Scaling & Zero-Trust Security

*[← Back to LexPlex Overview](../../../LEXPLEX.md) · [LexKernel Overview](../../../LEXKERNEL.md)*

A standard Kubernetes control plane (`kube-apiserver`, `etcd`, `kube-controller-manager`, `kube-scheduler`, `kubelet`) consumes **1.2–1.5 GiB of RAM** and writes continuous lease/heartbeat WAL churn to SSDs even when nothing in your cluster has changed. Lighter alternatives like K3s or Nomad still burn `300–500 MiB` and take seconds to elect a new leader on failure.

LexPlex embeds its entire Raft consensus engine, gossip scheduler, DNS server, `LexCAS` distributor, and signed HTTP control API inside **7 modular Lexell files running in `652 KiB` max RSS** — with **`0` idle disk writes** and **`7–8 ms` leader elections**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-raft-compare-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-raft-compare-light.svg">
  <img alt="Contrasting Kubernetes + etcd (~1.2-1.5 GiB RAM, 1,000-3,000 ms elections) and K3s/Nomad (~300-500 MiB) against LexPlex's embedded Raft control plane (652 KiB RAM, 7-8 ms election, 0 idle disk writes)" src="../charts/lexkernel-plex-raft-compare-light.svg">
</picture>

---

## 1. Separating Durable State (Raft) from Live Telemetry (10 ms Gossip)

LexPlex eliminates control-plane SSD wear and memory bloat through two architectural rules:

1. **Embed `lexdb_store` (`29.7K` LOC closure), not a full SQL server:** `lexplex` links LexDB's pure-Lexell copy-on-write B+tree page store (`lexdb_store.lxl`, `lexdb_page.lxl`, `lexdb_disk.lxl`, `lexdb_repl_net.lxl`) directly in-process, pinned to `QOS_CRITICAL_SYS`.
   - **Raft writes *only* declarative changes:** `nodes`, `services`, `placements`, `cas_manifests`, `vip_routes`, `secrets_meta`, and `kernel_releases`. Zero heartbeats or metrics ever enter the Raft log.
   - **Zero-stall CoW snapshot catch-up:** Joining or lagging nodes receive a pinned CoW B+tree checkpoint (`Store.hold(ckpt)`, `0` write stalls on the leader), streamed as `CRC32C`-verified 4 KiB pages into `lexplex.db.tmp` and atomically renamed before switching seamlessly to live 24-byte-header Raft WAL frames.
2. **10 ms lock-free UDP gossip (`0` disk I/O):** Every 10 ms, nodes broadcast 64-byte in-memory SWIM/UDP packets carrying node liveness, per-core `busyTscTotal` CPU load, WLM queue depths, and free NVMe/VirtIO DMA slots — feeding `LexWire` routing weights with zero disk touches.

---

## 2. Dynamic `3..16`-Node `Voter` + `Learner` Membership

Why not make all 16 servers Raft voters? Because waiting on 9-of-16 network fsync round-trips slows every deployment commit and stretches election timeouts.

LexPlex uses an asymmetrical **`Voter` + `Learner` topology** via single-step `ConfChange` (`POST /cluster/nodes` / `lexplex ctl node-add`):
- **3 or 5 Raft `Voters`:** Maintain **`7–8 ms` leader elections** and sub-millisecond 2-of-3 (or 3-of-5) quorum NVMe commits.
- **Up to 11 Authenticated `Learners` (Nodes `6..16`):** Stream the exact same signed Raft state updates in real time (`0` quorum latency penalty) to drive local `VipRoutePage` tables, DNS, and container placements.
- **Automatic sub-100 ms promotion:** When an operator decommissions a voter (`lexplex ctl node-remove`), the leader automatically promotes a healthy caught-up learner to `Voter` in **`73–95 ms`** with zero dropped commits.

---

## 3. Zero-Trust Control Plane & Ring-0 Management Fencing

LexPlex assumes multi-tenant workloads running inside the cluster are untrusted:

- **Ed25519 request signing + `4,096`-slot replay ring:** Every request to `:9442` must carry a valid Ed25519 signature over `(method, path, timestamp, nonce, body)` within a `±60 s` window. Unsigned requests return `401 Unauthorized`; tampered, stale, or replayed nonces return `403 Forbidden`, log `AUTH_REJECT` to RFC 5424 Syslog, and increment `lexplex_auth_failures_total`.
- **Strict typed JSON decoding:** All API payloads decode into statically typed Lexell records (`Serialize`/`Deserialize`), rejecting malformed or fuzzy JSON inputs cleanly (`400 Bad Request`) with zero memory-unsafety risk.
- **Ring-0 management-port firewall (`9440..9442`):** Inside `kernel/syscall_net.lxl`, any non-privileged tenant process attempting TCP or UDP `connect()`/`sendto()`/`bind()` against cluster Raft, gossip, or control API ports (`9440..9442`) is blocked immediately in Ring 0 with `-EACCES` (`errno = 13`).

---

## 4. Trade-Offs & Boundaries

- **Control catalog is not an application database:** Application tables never live inside `lexplex.db`. Stateful applications run dedicated [LexDB](../../../LEXDB.md) or PostgreSQL 18.7 tenant instances on top of the cluster so application query load can never contend with cluster coordination.

---

## 5. Verified Live Telemetry (Gates 47, 56 & 57)

- **`1,000`-run `SimNet` + `Fs.Sim` fuzz verification (Gate 47):** Randomized leader kills, asymmetric network partitions, packet drops, and torn-sector disk crashes produced **`0` split-brain commits** and **`0` B+tree CRC errors** across `1,798` CoW snapshot transfers; 3-VM live KVM election completed in **`7–8 ms`** at **`652 KiB` max RSS**.
- **Dynamic 4-VM online scaling (Gate 56):** Modular 7-file `lexplex` (`0` borrow warnings, `652 KiB` RSS) dynamically joined Learner Node 3 online and evicted Voter Node 2 with automatic Learner→Voter promotion in **`73–95 ms`** (`0` lost commits).
- **Cryptographic & Ring-0 fencing audit (Gate 57):** Verified `401`/`403` Ed25519 replay rejection, `10/10` malformed JSON fuzz payloads rejected (`400`), and `10/10` tenant TCP/UDP probes against `9440..9442` blocked in Ring 0 (`-EACCES`).

```bash
python3 lexell/kernel-poc/tests/test_lexplex_3node.py
```

*Next: [Blast-Radius Cell Sizing & Horizontal Multi-Cell Scaling →](blast-radius-cells.md)*
