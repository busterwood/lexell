# Zero-Reboot Canary OS Rollouts, CLI & Agentless Monitoring

*[← Back to LexPlex Overview](../../../LEXPLEX.md) · [LexKernel Overview](../../../LEXKERNEL.md)*

Even if applications deploy in milliseconds, operating-system kernel CVEs still force traditional Linux + Kubernetes fleets into rolling node drains, reboots, cold page caches, and multi-hour maintenance windows — plus a tangle of DaemonSet agents just to scrape metrics and ship audit logs.

Paired with [LexKernel's top-of-loop live hot-swap](../lexkernel/live-hotswap.md), LexPlex turns fleet-wide OS patching into a **post-quantum cryptographically signed (`Ed25519 + ML-DSA-87` / CNSA 2.0 `ML-DSA-87` over `SHA-384`), zero-reboot canary rollout with automatic millisecond rollback**, and ships native Prometheus, RFC 5424 Syslog, and [LexWatch](../../../LEXWATCH.md) telemetry out of the single `2.4 MB` `lexplex` binary (`16.5 MiB` live KVM RSS).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-canary-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-canary-light.svg">
  <img alt="Flowchart showing post-quantum (Ed25519 + ML-DSA-87 / CNSA 2.0) signature verification, 1.7 ms live canary hot-swap on Server 1, FFDC fault check, healthy fleet rollout or automatic 1.6 ms rollback" src="../charts/lexkernel-plex-canary-light.svg">
</picture>

---

## 1. Signed Canary Kernel Rollout & `FFDC` Auto-Rollback State Machine

Every fleet kernel upgrade (`POST /kernel/rollout` / `lexplex ctl rollout`) executes a strict 4-stage safety protocol:

1. **RAM-only root keys & mandatory Hybrid PQC (`HYBRID_DSA87`) verification:** Operator public/private keys live strictly in volatile `tmpfs` (`/run/secrets`, `0` secret bytes ever written to `ext4`). Every candidate `kernel_v2.elf` carries a `HYBRID_DSA87` (`Ed25519 + ML-DSA-87`, or `CNSA2_MLDSA87` under `cnsa2-strict`) signature over `SHA-384(kernel_v2.elf)` (`ctx = "lexplex.kernel.v1"`). Tampering with either signature half or sending legacy `0x01` Ed25519 is rejected immediately with `403 Forbidden`, increments `lexplex_auth_failures_total`, and emits a Syslog `AUTH_REJECT` alert.
2. **Stage 1 — Canary live hot-swap (`~1.7 ms`, `0` dropped sockets):** `lexplex` records Canary Node 1's baseline `/proc/ffdc` fault sequence counter (`writeSeq`), validates `HotSwapHeader` (`CORE_SCHEMA_V3` ABI compatibility), and triggers `SYS_LEXELL_KEXEC_CORE`. All cores on Node 1 roll onto `kernel_v2.elf` at an empty stack boundary in **`~1.7 ms`** while active TCP sockets, open files, and container PIDs remain untouched.
3. **Stage 2 — Live `FFDC` soak gate (`~1.6 ms` auto-rollback on fault):** During the canary observation window under real traffic, `lexplex` watches `/proc/ffdc`. If the new kernel trips **even one** isolated Functional Recovery (`FRR`) task trap (`ffdc.writeSeq > baseline`), Canary Node 1 **automatically hot-swaps back to the known-good previous kernel in `~1.6 ms`**, emits a critical Syslog rollback alert, and aborts the cluster rollout — leaving Nodes 0 and 2 completely untouched.
4. **Stage 3 — Sequential fleet completion:** Only after Canary Node 1 passes with `0` FFDC faults does the leader roll `kernel_v2.elf` across the remaining cluster servers one at a time.

---

## 2. Unified CLI (`lexctl`) for Central IT & App Teams

There is no separate `kubectl`, `etcdctl`, `docker`, or `helm` toolchain to synchronize. **`lexctl`** (`lexell/cmd/lexctl.lxl`) signs every command with mandatory `HYBRID_DSA87` (or `CNSA2_MLDSA87` under `--profile cnsa2-strict`) and cleanly separates Central IT infrastructure ops from app-team deployments:

```bash
# Central IT — provision cluster & team post-quantum keys
lexctl admin keygen --profile hybrid-pqc --nodes 16 --out /run/secrets
lexctl admin keygen --team payments --out ./keys

# Central IT — grant a team enclave & inspect/drain cluster nodes
lexctl admin grant issue -f payments-grant.yaml
lexctl admin nodes
lexctl admin drain 2            # no new connections to what runs on node 2
lexctl admin undrain 2

# Central IT — sign & canary hot-swap a new LexKernel ELF across the cluster
lexctl admin kernel sign kernel_v2.elf
lexctl admin kernel rollout kernel_v2.elf --version 0.2.0-lexplex-v2 --canary 1

# App Teams — deploy, observe & debug strictly inside their own enclave
lexctl up -f lex.yaml
lexctl status && lexctl top
lexctl logs authorizer -f
lexctl exec authorizer -- /bin/sh
```

**Draining a node** is kept in Raft, so it holds on every node and through leader changes and
restarts until `undrain`. `lexctl admin nodes` shows it as `drained=true`. While a node is
drained:

- Its services get **no new connections**, by name, VIP or ingress. Connections that are open
  stay. Nothing is stopped or moved, and all replicas of a service run on one node, so **those
  services are unavailable** until you deploy them to another node or undrain.
- A deploy or rollback to the node is refused.
- **Failover still happens.** If a leased service's primary is gone and its standby is on the
  drained node, the standby takes over, gets connections there, and the node's console says so.
  A drain never turns a dead primary into an outage. A service that has failed over stays
  reachable on a drained node until it is deployed again.

Nodes that run an older LexPlex ignore this: their own callers and HTTP ingress still reach
the drained node. While the leader is older, deploys to it go ahead. A
`drain` that an older node handles (because it was asked, or led) is kept in its memory only,
though the answer looks the same, and it has no `undrain`. Upgrade all nodes before you rely
on it.

→ *Full app-team walkthrough:* **[Developer Experience, `lexctl` & Multi-Team Enclaves](developer-experience-and-teams.md)**

---

## 3. Agentless Enterprise Observability & Bare-Metal Readiness

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-observability-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-observability-light.svg">
  <img alt="Live kernel counters, FFDC snapshots, and cluster state flowing directly from lexplex into Prometheus/Grafana and Splunk/Datadog/Elastic via Syslog with zero sidecar agents" src="../charts/lexkernel-plex-observability-light.svg">
</picture>

- **Native Prometheus endpoint (`GET /metrics`):** Exports per-node CPU utilization, zero-wakeup idle residency, `/proc/ffdc` fault counters, Raft term & commit index, embedded DNS queries/hits/`NXDOMAIN` (`lexplex_dns_*`), `LexCAS` chunk & GC byte totals, authentication rejections (`lexplex_auth_failures_total`), and kernel hot-swap/rollback counters — zero `node_exporter` DaemonSets needed.
- **Structured RFC 5424 UDP Syslog:** Streams tamper-evident audit records straight to Splunk, Datadog, or Elastic on every rejected signature, cluster membership change, canary upgrade, or automatic rollback.
- **Identical on cloud VMs & bare metal:** Runs unchanged over cloud VirtIO or physical servers using Ring-3 Intel `e1000e` / I225/I226 `igc` 2.5GbE drivers, per-core PCIe NVMe SSDs, CMOS RTC + built-in SNTP clock synchronization, and Gratuitous ARP (`GARP`) switch announcements.

---

## 4. Trade-Offs & Boundaries

- **ABI-compatible live swaps vs. cross-schema upgrades:** Millisecond `kexec_core` live hot-swaps require matching `CoreLocal` `schemaVersion` (`CORE_SCHEMA_V3`), covering security patches, syscall fixes, and driver/protocol updates. Rare changes that alter the binary layout of `CoreLocal` bump `schemaVersion` and use a fast rolling node drain instead of risking memory misinterpretation.

---

## 5. Verified Live Telemetry (Gates 50 & 60)

- **Gate 50 (3-VM KVM Canary & Auto-Rollback):** Verified `/run/secrets` strictly in `tmpfs` (`0` secrets on `ext4`); tampered image rejected (`403`); post-quantum (`HYBRID_DSA87`) signed `kernel_v2.elf` live-upgraded all 3 VMs in **`~1.7 ms`** while serving **`60/60` live requests (`0` dropped, `0` PID changes)**; injected faulty `kernel_bad.elf` tripped `FFDC` delta `1` on Canary Node 1 → **automatic `1.6 ms` rollback to `v2`** and rollout abort (Nodes 0 & 2 untouched); Prometheus `/metrics` and `4` RFC 5424 Syslog packets verified live.
- **Gate 60 (Zero-VirtIO Bare-Metal):** Verified live on `q35` + `intel-iommu` (`virtio_irqs=0`) with secondary-bus NVMe, VT-d-fenced `e1000e`, CMOS RTC + SNTP, and `3×` `GARP` switch announcements in **`0.67 s`**.

```bash
python3 lexell/kernel-poc/tests/test_lexplex_3node.py
python3 lexell/kernel-poc/tests/test_bare_metal.py
```

*Next: [Deduplicated Linux Containers, Memory Sharing & Multi-Tenant Isolation (`LexCAS`) →](containers-and-lexcas.md)*
