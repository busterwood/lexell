# Zero-Reboot Canary OS Rollouts, CLI & Agentless Monitoring

*[← Back to LexPlex Overview](../../../LEXPLEX.md) · [LexKernel Overview](../../../LEXKERNEL.md)*

Even if applications deploy in milliseconds, operating-system kernel CVEs still force traditional Linux + Kubernetes fleets into rolling node drains, reboots, cold page caches, and multi-hour maintenance windows — plus a tangle of DaemonSet agents just to scrape metrics and ship audit logs.

Paired with [LexKernel's top-of-loop live hot-swap](../lexkernel/live-hotswap.md), LexPlex turns fleet-wide OS patching into a **cryptographically signed, zero-reboot canary rollout with automatic millisecond rollback**, and ships native Prometheus and RFC 5424 Syslog telemetry out of the single `652 KB` `lexplex` binary.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-canary-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-canary-light.svg">
  <img alt="Flowchart showing Ed25519 signature verification, 1.7 ms live canary hot-swap on Server 1, FFDC fault check, healthy fleet rollout or automatic 1.6 ms rollback" src="../charts/lexkernel-plex-canary-light.svg">
</picture>

---

## 1. Signed Canary Kernel Rollout & `FFDC` Auto-Rollback State Machine

Every fleet kernel upgrade (`POST /kernel/rollout` / `lexplex ctl rollout`) executes a strict 4-stage safety protocol:

1. **RAM-only root keys & Ed25519 verification:** Operator public/private seeds live strictly in volatile `tmpfs` (`/run/secrets`, `0` secret bytes ever written to `ext4`). Every candidate `kernel_v2.elf` image carries an detached Ed25519 operator signature verified by `lexplex` before staging; unsigned or tampered images are rejected immediately with `403 Forbidden`, increment `lexplex_auth_failures_total`, and emit a Syslog `AUTH_REJECT` alert.
2. **Stage 1 — Canary live hot-swap (`~1.7 ms`, `0` dropped sockets):** `lexplex` records Canary Node 1's baseline `/proc/ffdc` fault sequence counter (`writeSeq`), validates `HotSwapHeader` (`CORE_SCHEMA_V2` ABI compatibility), and triggers `SYS_LEXELL_KEXEC_CORE`. All cores on Node 1 roll onto `kernel_v2.elf` at an empty stack boundary in **`~1.7 ms`** while active TCP sockets, open files, and container PIDs remain untouched.
3. **Stage 2 — Live `FFDC` soak gate (`~1.6 ms` auto-rollback on fault):** During the canary observation window under real traffic, `lexplex` watches `/proc/ffdc`. If the new kernel trips **even one** isolated Functional Recovery (`FRR`) task trap (`ffdc.writeSeq > baseline`), Canary Node 1 **automatically hot-swaps back to the known-good previous kernel in `~1.6 ms`**, emits a critical Syslog rollback alert, and aborts the cluster rollout — leaving Nodes 0 and 2 completely untouched.
4. **Stage 3 — Sequential fleet completion:** Only after Canary Node 1 passes with `0` FFDC faults does the leader roll `kernel_v2.elf` across the remaining cluster servers one at a time.

---

## 2. Single-Binary CLI (`lexplex`)

There is no separate `kubectl`, `etcdctl`, `docker`, or `kubeadm` toolchain to synchronize. `lexplex` provides four built-in subcommands (`daemon`, `keygen`, `sign`, `ctl`) where every `ctl` command automatically signs requests with the operator's Ed25519 key:

```bash
# Provision Ed25519 cluster & operator keys for up to 16 servers (5 voters + 11 learners)
lexplex keygen --nodes 16 --base-ip 10.42.0.10 --out /run/secrets

# Sign a newly compiled LexKernel ELF image offline
lexplex sign --key /run/secrets/operator_root.seed --in kernel_v2.elf --out kernel_v2.sig

# Query signed cluster health, Raft roles, and WLM load
lexplex ctl status
lexplex ctl nodes

# Add a learner node or decommission a voter online (automatic learner promotion)
lexplex ctl node-add 4 10.42.0.14 <ed25519-pub-hex> learner
lexplex ctl node-remove 2

# Reclaim unreferenced container manifests & chunks (preserving active + rollback versions)
lexplex ctl cas-gc
```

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

- **ABI-compatible live swaps vs. cross-schema upgrades:** Millisecond `kexec_core` live hot-swaps require matching `CoreLocal` `schemaVersion` (`CORE_SCHEMA_V2`), covering security patches, syscall fixes, and driver/protocol updates. Rare changes that alter the binary layout of `CoreLocal` bump `schemaVersion` and use a fast rolling node drain instead of risking memory misinterpretation.

---

## 5. Verified Live Telemetry (Gates 50 & 60)

- **Gate 50 (3-VM KVM Canary & Auto-Rollback):** Verified `/run/secrets` strictly in `tmpfs` (`0` secrets on `ext4`); tampered image rejected (`403`); signed `kernel_v2.elf` live-upgraded all 3 VMs in **`~1.7 ms`** while serving **`60/60` live requests (`0` dropped, `0` PID changes)**; injected faulty `kernel_bad.elf` tripped `FFDC` delta `1` on Canary Node 1 → **automatic `1.6 ms` rollback to `v2`** and rollout abort (Nodes 0 & 2 untouched); Prometheus `/metrics` and `4` RFC 5424 Syslog packets verified live.
- **Gate 60 (Zero-VirtIO Bare-Metal):** Verified live on `q35` + `intel-iommu` (`virtio_irqs=0`) with secondary-bus NVMe, VT-d-fenced `e1000e`, CMOS RTC + SNTP, and `3×` `GARP` switch announcements in **`0.67 s`**.

```bash
python3 lexell/kernel-poc/tests/test_lexplex_3node.py
python3 lexell/kernel-poc/tests/test_bare_metal.py
```

*Next: [Deduplicated Linux Containers, Memory Sharing & Multi-Tenant Isolation (`LexCAS`) →](containers-and-lexcas.md)*
