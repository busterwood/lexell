# LexSysplex: Mainframe Multi-Node Orchestration Without Kubernetes

*[← Back to LexKernel Overview](../../../LEXKERNEL.md)*

Running a resilient cluster of 3 to 16 servers today typically requires pulling in **millions of lines of orchestration glue** — Docker, `containerd`, Kubernetes, `etcd`, CNI overlay networks, `iptables`, and Envoy sidecar proxies — burning gigabytes of RAM per node just to route packets and restart containers.

**LexSysplex** replaces that entire stack with a single **pure-Lexell Ring-3 daemon (`lexplex.lxl`, `652 KiB` RSS)** paired with a tiny **~250-line lock-free VIP routing hook** in LexKernel — bringing mainframe Parallel Sysplex reliability, sub-10 ms stateful failover, and zero-reboot fleet kernel upgrades to standard bare-metal or OpenStack servers.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-sysplex-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-sysplex-light.svg">
  <img alt="LexSysplex 3-node architecture diagram showing embedded 652 KiB Raft control plane, LexCAS 5 ms deployments, 16-byte LexWire VIP routing with SLA tags, 2-4 ms kill -9 hot standby failover, and 1.6 ms signed canary kernel hot-swaps" src="../../docs/charts/lexkernel-sysplex-light.svg">
</picture>

---

## Why 3 to 16 servers per cell?

The `3–16` server range is an **intentional reliability boundary**, not a ceiling on fleet size:

- **Why a minimum of 3:** Split-brain-free high availability requires a majority quorum (2 of 3 voters) so any single server can lose power abruptly while the cluster keeps serving cleanly.
- **Why an upper limit of 16 per cell (blast-radius containment — and huge single-cell capacity):** Sixteen modern bare-metal servers already represent **2,000–4,000+ CPU cores, tens of terabytes of RAM, and terabits of NVMe/network bandwidth** — and because LexKernel safely sustains high utilization without tail-latency collapse, a single 16-server cell replaces a much larger Linux fleet. Giant 500-node clusters fail catastrophically when one bad config push, `etcd` hiccup, or control-plane bug takes down an entire region at once. Following the same **cell architecture** proven by IBM Parallel Sysplex, AWS, and Google, capping each cell at 3–16 servers on a low-latency rack guarantees:
  1. **Zero control-plane bloat:** 3–5 Raft voters plus worker nodes keep the entire cluster routing table inside a single 4 KiB page and 10 ms health gossip negligible (`652 KiB` daemon RSS).
  2. **Deterministic millisecond speed:** Leader elections (`7–8 ms`), deploys (`5 ms`), and hard-failover promotion (`2–4 ms`) stay fast and predictable under load.
- **How you scale to hundreds or thousands of servers:** Instead of making one failure domain bigger, you stamp out **multiple independent LexSysplex cells** behind standard load balancers, sharing zero control-plane state — so a fault or bad deployment in Cell A can never touch Cell B.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-sysplex-cells-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-sysplex-cells-light.svg">
  <img alt="Side-by-side diagram contrasting a giant 500-node monolithic Kubernetes cluster with shared fate against independent 3 to 16 server LexSysplex cells behind a standard external load balancer" src="../../docs/charts/lexkernel-sysplex-cells-light.svg">
</picture>

---

## Five Mainframe Pillars Across Servers

### 1. Tiny Embedded Raft Control Plane + Zero-Disk WLM Gossip (**Gate 47**)
- **Embedded `lexdb_store` Raft:** Stores only declarative cluster state (`nodes`, `services`, `placements`, `kernel_releases`) across 2-of-3 Raft quorums with mutual **Ed25519** peer authentication and live CoW checkpoint snapshot sync (`Store.hold`, zero write stalls). Verified across **1,000 randomized crash/partition/torn-sector fuzz runs** (`0` split-brain commits, `0` B+tree checksum errors) and **3 live KVM VMs** (**`7–8 ms` leader election**, **`652 KiB` RSS**).
- **Zero-disk 10 ms `WLM` UDP Gossip:** Heartbeats, CPU utilization, and disk DMA queue headroom flow over 64-byte UDP datagrams — **zero Raft disk writes** while idle.

### 2. Replacing Docker & OCI Containers (`LexCAS`) (**Gate 48**)

Traditional containers solve packaging by wrapping entire Linux root filesystems inside gzipped multi-layer OCI tarballs (`100–500 MiB` each), pulling them over the network, decompressing them onto stacked `overlayfs` mounts, and booting a heavyweight `containerd` + `runc` runtime. Even if 30 services on the same server all use the exact same `libc`, `libssl`, and language runtime, slightly different base layers force every container to duplicate files on disk and in memory — turning simple deploys into multi-second cold starts.

**`LexCAS` throws away tarballs, decompression, and `overlayfs` completely** while still running both single-file native binaries (Lexell, Go, Rust) **and** existing unpacked Linux/OCI rootfs trees:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-sysplex-oci-vs-lexcas-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-sysplex-oci-vs-lexcas-light.svg">
  <img alt="Side-by-side comparison and bar charts contrasting Traditional Docker/OCI containers against LexCAS + Zero-Copy RAM Sharing across cold deploy time (5-7 ms vs 2,000-10,000 ms) and 30-service shared RAM deduplication" src="../../docs/charts/lexkernel-sysplex-oci-vs-lexcas-light.svg">
</picture>

- **Automatic cluster-wide deduplication (`lexpack`):** Every binary or unpacked OCI directory is sliced into **64 KiB SHA-256 chunks** indexed by a tiny `< 4 KiB` manifest. Shared libraries like `libc.so.6` and `libssl.so` are stored **once** across the entire cell — never downloaded or stored twice.
- **5-millisecond verified deployments (zero mid-run crashes):** When scheduling a service onto a server, `lexplex` pulls *only* the missing 64 KiB chunks directly from neighboring servers' RAM caches, verifies 100% of SHA-256 hashes locally, and pins them on local storage **before** routing traffic (**`5–7 ms` live in Gate 48** — hundreds of times faster than Docker pull + unpack, with zero risk of network page-fault crashes hours later).
- **Zero-copy RAM sharing across 30+ isolated apps:** When 30 services on the same server run shared code or libraries from `LexCAS`, LexKernel maps the **exact same read-only physical RAM pages** into all 30 address spaces (`GRANT_MODE_SHARE_RO`, hardware write-protected) — **0 bytes copied** and up to 30× less RAM than isolated container page caches.
- **Hard built-in isolation without a container daemon:** Every spawned service runs inside its own immutable manifest root with irreversibly dropped capabilities (`Tcb.caps`) and a strict per-service RAM ceiling (`memLimitPages` → clean `ENOMEM` if an app tries to leak memory, leaving the server and neighboring services untouched).

---

### 3. Zero-Overlay VIP Routing & OpenStack-Safe `LexWire` (**Gate 48**)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-sysplex-cas-wire-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-sysplex-cas-wire-light.svg">
  <img alt="Diagram showing LexCAS chunk pinning and LexWire zero-overlay VIP routing with 16-byte headers, 1360 B OpenStack-safe MSS, SLA propagation, and stale-generation NACK protection" src="../../docs/charts/lexkernel-sysplex-cas-wire-light.svg">
</picture>

- **No CNI bridges, no `iptables`, no Envoy sidecars:** Unmodified apps simply call `bind(0.0.0.0:8080)` and `connect(100.64.0.10:8080)` with zero port collisions across services.
- **Priority & security built into the wire:** Ring 0 translates cluster VIPs via a lock-free 4 KiB `VipRoutePage` weighted by live 10 ms `WLM` headroom, wraps traffic in a **16-byte `LexWire` header** clamped to **1,360-byte MSS** (fitting cleanly inside OpenStack VXLAN/Geneve overlays with zero fragmentation), carries `EnclaveTag` (`QOS_LATENCY_SLA`) end-to-end across servers, and immediately rejects stale placement generations (`LEXWIRE_STALE_ROUTE`, **0 cross-tenant leaks**).

### 4. Compiler-Verified NonStop Failover & Honest Partition Policies (**Gate 49**)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-sysplex-failover-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-sysplex-failover-light.svg">
  <img alt="Timeline diagram showing zero-split-brain hard failover after kill -9 on Node 1: 250 ms quorum lease + 20 ms guard band followed by 2-4 ms in-memory promotion on Node 2 and seamless Sysplex Distributor cutover with 0 lost commits" src="../../docs/charts/lexkernel-sysplex-failover-light.svg">
</picture>

- **`lxlc --deterministic`:** Statically rejects raw hardware instructions, wall-clock time, RNG, threads, and POSIX signals in stateful actors so replicas stay 100% deterministic without trap overhead.
- **Explicit Partition Policies:** Stateless services use `PartitionPolicy.Survive` (staying online through network splits), while single-writer stateful primaries use `PartitionPolicy.FenceOnLeaseExpiry` (`250 ms` quorum lease + `20 ms` guard band guaranteeing zero split-brain).
- **Proven live under hard `kill -9`:** Killing Node 1's **entire QEMU VM** mid-workload triggered a **`2–4 ms` post-guard-band promotion** on Node 2 with **zero lost acknowledged transactions** (`25/25` preserved) seamlessly routed by the **Sysplex Distributor**.

### 5. Ed25519-Signed Fleet Canary Hot-Swaps & Auto-Rollback (**Gate 50**)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-sysplex-canary-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-sysplex-canary-light.svg">
  <img alt="Flowchart showing Ed25519 signature verification against RAM-only /run/secrets, 1.7 ms live canary hot-swap on Node 1, healthy fleet rollout across remaining nodes, or automatic 1.6 ms rollback and rollout abort on FFDC fault detection" src="../../docs/charts/lexkernel-sysplex-canary-light.svg">
</picture>

- Cluster root keys live strictly in unswappable `tmpfs` `/run/secrets` (`debugfs` verified **0 secrets on `ext4`**). Unsigned or tampered kernel upgrades are rejected immediately with `403 Forbidden`.
- Valid signed upgrades roll out **1 canary node first** in **`~1.7 ms`** with **`60/60` zero-drop live requests** (`0` service restarts, `0` reboots). If a faulty canary triggers an `FFDC` kernel soft-trap, it **automatically rolls back in `1.6 ms`** and aborts the fleet rollout before any other node is touched.

---

## Metrics, Audit Trails & Enterprise Monitoring

Instead of deploying separate `node_exporter`, Fluentd, and security-agent containers onto every server, `lexplex` exposes standard enterprise observability directly at the cell border with **zero extra agents and zero disk I/O**:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-sysplex-observability-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-sysplex-observability-light.svg">
  <img alt="Diagram showing live kernel /proc counters, FFDC snapshots, and Raft/LexCAS cluster state flowing directly through lexplex into Prometheus/Grafana (GET /metrics) and Splunk/Datadog/Elastic (RFC 5424 Syslog) with zero sidecar agents" src="../../docs/charts/lexkernel-sysplex-observability-light.svg">
</picture>

- **Prometheus / OpenMetrics (`GET /metrics`):** Standard text exposition scraped directly by Prometheus and Grafana, reporting live per-node CPU busy ticks, `0` idle wakeups, `FFDC` fault counts, Raft term & commit index, `LexCAS` cache hits/stored chunks, live `WLM` gossip peer count, and kernel rollout/rollback totals.
- **Outbound RFC 5424 Syslog:** Streams structured audit records over UDP directly to existing SIEM pipelines (Splunk, Datadog, Elastic) whenever an unsigned kernel is rejected (`SECURITY_SIG_REJECT`), a signed fleet upgrade completes (`KEXEC_UPGRADE_OK`), or an `FFDC` soft-trap triggers an automatic canary rollback (`KEXEC_CANARY_ROLLBACK`).

---

## Reproducing Locally

```bash
# Run all 4 LexSysplex multi-node gates (1,000-run Raft fuzz + Gates 47–50 on 3 live KVM VMs)
python3 lexell/kernel-poc/tests/test_sysplex_3node.py
```

*See also: [LexSysplex Engineering Specification](LEXSYSPLEX_PLAN.md) · [Zero-Downtime Reliability & Live Hot-Swap](RELIABILITY_AND_HOTSWAP.md) · [Verification & Live KVM Gate Matrix](VERIFICATION_AND_GATES.md)*
