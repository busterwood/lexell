# LexPlex: Mainframe Clustering Without Kubernetes

*[← Back to LexPlex Overview](../../../LEXPLEX.md) · [LexKernel Overview](../../../LEXKERNEL.md)*

Running an app reliably across 3 to 16 servers today usually means adopting a massive stack — Docker, `containerd`, Kubernetes, `etcd`, virtual overlay networks, `iptables`, and Envoy sidecar proxies. That plumbing adds **millions of lines of code** and burns gigabytes of memory on every server just to ship files, route traffic, and restart failed apps.

Inspired by five decades of fault-tolerant mainframe engineering (such as Tandem NonStop process pairs and classic multi-node clustering), **LexPlex** brings sub-millisecond failover and WLM-style end-to-end SLA scheduling to commodity x86-64 servers. **LexPlex** replaces that entire stack with a **single tiny daemon (`652 KiB` of memory)** plus a small built-in routing table inside LexKernel. You get fast deployments, priority-aware networking, millisecond automatic failover when a server dies, and zero-reboot kernel upgrades — without needing a dedicated platform team to babysit Kubernetes.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-plex-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-plex-light.svg">
  <img alt="LexPlex 3-node architecture overview showing 652 KiB control plane, 5 ms deploys, zero-overlay VIP routing, 2-4 ms failover, and 1.6 ms signed canary kernel hot-swaps" src="../../docs/charts/lexkernel-plex-light.svg">
</picture>

---

## Why 3 to 16 servers per cluster?

The `3–16` server range is an **intentional safety boundary**, not a limit on how big your infrastructure can grow:

- **Why at least 3 servers:** To stay online safely if a machine dies, you need a majority vote (at least 2 of 3) so two halves of a cluster can never accidentally think they are both in charge.
- **Why stop at 16 servers per cluster:** Sixteen modern servers already pack **2,000–4,000+ CPU cores and tens of terabytes of RAM** — and because LexKernel runs safely near full CPU utilization, one 16-server cluster does the work of a much larger Linux fleet. Meanwhile, giant 500-node Kubernetes clusters fail catastrophically when a single bad config push or control-plane bug takes down the whole fleet at once. Keeping each LexPlex cluster to 3–16 servers on one fast rack keeps the control plane tiny (`652 KiB`), elections instant (`7–8 ms`), and failures strictly contained.
- **How you scale to hundreds or thousands of servers:** You don't stretch one cluster bigger — you run **multiple independent LexPlex clusters** side by side behind a standard load balancer. Because clusters share zero control-plane state, an outage or bad rollout in Cluster A can never touch Cluster B.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-plex-clusters-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-plex-clusters-light.svg">
  <img alt="Side-by-side diagram contrasting a giant 500-node monolithic Kubernetes cluster with shared fate against independent 3 to 16 server LexPlex clusters behind a standard external load balancer" src="../../docs/charts/lexkernel-plex-clusters-light.svg">
</picture>

---

## How the five pieces fit together

### 1. A tiny cluster brain that doesn't hammer your disks
Traditional cluster databases like `etcd` burn gigabytes of RAM and constantly write heartbeats and status churn to disk. LexPlex splits the job in two:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-plex-raft-compare-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-plex-raft-compare-light.svg">
  <img alt="Comparison and bar charts contrasting Kubernetes + etcd (~1.2-1.5 GiB RAM, 1,000-3,000 ms elections) and K3s/Nomad (~300-500 MiB) against LexPlex's embedded Raft control plane (652 KiB RAM, 7-8 ms election, 0 idle disk writes)" src="../../docs/charts/lexkernel-plex-raft-compare-light.svg">
</picture>

- **Cluster state (saved safely across 3–5 voters + up to 11 learners):** Only real changes — which services should run, where they are placed, cluster membership, and approved kernel versions — are written to disk, protected by cryptographic server-to-server authentication. Clusters grow dynamically from **3 to 16 servers** via single-step `Voter` + `Learner` joins (`POST /cluster/nodes`): keeping 3–5 voters preserves **`7–8 ms` elections** and sub-millisecond commits while additional servers join as authenticated learners with automatic promotion if a voter is decommissioned (**`652 KiB` RAM**, verified across **1,000 simulated crash & network-split runs** with zero corruption).
- **Live health & load (memory only):** Every 10 milliseconds, servers broadcast tiny health packets with their current CPU load and disk queue headroom — **zero disk writes** while running.
- **Mandatory Post-Quantum Zero-Trust Control Plane:** Every node, kernel hot-swap image, `TeamGrant`, and `:9442` control request uses mandatory **Hybrid PQC (`Ed25519 + ML-DSA-87`)** signatures (`+/- 60 s` window + `4,096`-slot replay protection + 5-minute `HMAC-SHA-384` `POST /auth/session` tokens), server-to-server Raft `:9440` traffic is encrypted with **`X25519 + ML-KEM-1024` + `AES-256-GCM`**, and `10 ms` UDP gossip is encrypted and authenticated (`AES-256-GCM` under a rotating key from Raft, replays refused; `116 B` datagrams to `:9442`/udp). A single `--crypto-profile=cnsa2-strict` switch enforces pure CNSA 2.0 (`ML-DSA-87` + `ML-KEM-1024` + `SHA-384` + `AES-256-GCM`). Classical-only `0x01` Ed25519 is unconditionally rejected.
- **Sealed traffic between nodes:** service traffic between two nodes is encrypted and authenticated (AES-256-GCM, keys over the Raft handshake on `:9444`, new every hour), with `lexctl admin mesh off|on <node>` for going back to an older version on one node ([LEXNET_MESH.md](LEXNET_MESH.md)). `lexplex`'s own calls between nodes on `:9442` are sealed too, with a second set of pair keys and nothing from the kernel ([LEXPLEX_CONTROL_ENCRYPTION.md](LEXPLEX_CONTROL_ENCRYPTION.md)), and so is its gossip.
- **Multi-Team Enclaves & `lexctl`:** Central IT signs `TeamGrant` records giving teams (`payments`, `checkout`, etc.) scoped `<service>.<team>.lex` DNS, encrypted `/run/team-secrets`, hard quotas, and fail-closed Ring-0 O(1) VIP bitmask fencing (`-EACCES` on unauthorized cross-team or underlay `9440..9444`/`30000..39999` traffic). Teams deploy unmodified Go, PostgreSQL, Node.js, and native Lexell workloads via `lexctl up`, `lexctl import oci`, `lexctl status`/`top`, `lexctl logs`, `lexctl exec`, and `lexrun`.

---

### 2. Replacing Docker & OCI containers (`LexCAS`)

Traditional containers bundle whole Linux filesystems into `100–500 MiB` compressed tarballs, pull them across the network, unzip them onto layered virtual filesystems, and boot a container daemon plus runtime wrappers. Even if 30 services on the same server all use the same `libc`, TLS library, and runtime, separate container layers end up duplicating those files on disk and in memory — turning routine deploys into multi-second cold starts.

**LexCAS gets rid of tarballs, unzipping, and layered filesystems** while still running both native binaries and your existing Linux apps:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-plex-oci-vs-lexcas-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-plex-oci-vs-lexcas-light.svg">
  <img alt="Side-by-side comparison and bar charts contrasting Traditional Docker/OCI containers against LexCAS + Zero-Copy RAM Sharing across cold deploy time (5-7 ms vs 2,000-10,000 ms) and 30-service shared RAM deduplication" src="../../docs/charts/lexkernel-plex-oci-vs-lexcas-light.svg">
</picture>

- **Store shared libraries once, not 30 times:** Any app or unpacked Linux container directory is automatically split into small 64 KiB content-addressed pieces. Proven live with two distinct `3.8 MiB` dynamically-linked Linux (`glibc`) container trees (`oci-web` and `oci-worker`): **`99.5%` of bytes (`59` of `61` chunks)** were deduplicated and hardlinked directly on disk — only `17 KiB` of unique files crossed the network for the second container!
- **4-millisecond deduplicated deploys:** Deploying the first full `3.8 MiB` container cold over the LAN took **`185 ms`**; deploying the second container sharing those libraries took just **`4 ms`**, with every piece verified locally before starting and each container isolated inside its own `chroot` root.
- **636 KiB per extra running Linux container & automated garbage collection:** Running **8 concurrent isolated dynamic `glibc` containers** side by side (`4` web + `4` worker) pinned **`851` shared read-only pages (`3.4 MiB`)** once in RAM — adding just **`636 KiB` per extra full Linux container** (hardware write-protected, zero bytes copied). Every tenant container runs non-root (`uid 10000+`) with isolated `/proc`, cross-service `kill` fencing, port-bind restrictions, fork-bomb caps (`-EAGAIN`), and hard memory limits (`-ENOMEM`). As you deploy new versions (`v1 → v2 → v3`), mark-and-sweep **`LexCAS` GC (`POST /cas/gc`)** retains your active version plus rollback history and automatically reclaims retired roots and unused chunks.

---

### 3. Simple, zero-overlay networking & built-in DNS (`LexWire`)

Kubernetes networking usually layers CoreDNS pods, virtual Ethernet pairs, software bridges, thousands of firewall rules, and sidecar proxies in front of every app — adding latency and operational headaches.

**Here is a simple example of how LexWire works instead:**

> Suppose your **Web Frontend** on Server 2 needs to call your **Payments Service**.
>
> 1. When you deploy `payments`, LexPlex **automatically assigns it a permanent cluster IP** (like `100.64.0.10`, saved in Raft so re-deploys keep the exact same address) and registers `payments.lex` in every server's built-in DNS.
> 2. Your frontend code simply connects to **`payments.lex:8080`** (or `payments.svc.lex` / `payments`) using standard Linux DNS & sockets — **zero hardcoded IPs, zero CoreDNS cluster, zero sidecar proxies, zero firewall rules**. `lexplex`'s local UDP `:53` responder answers from memory in **`~1.7 ms`**.
> 3. LexKernel looks up `100.64.0.10:8080` in a built-in O(1) kernel routing table (supporting up to **1,024 cluster VIPs**) and automatically picks the healthiest, least-busy copy of Payments (say, on Server 1). On bare-metal switches, external North-South VIP failovers also broadcast Gratuitous ARP (`GARP`) announcements automatically so physical switches re-learn MACs immediately.
> 4. Before the packet leaves Server 2, LexKernel stamps a **16-byte tag** onto it carrying two things: the request's **priority level** (for example, *Latency-Sensitive*) and the **exact version number** of the Payments instance it expects to reach — sized to travel cleanly across cloud networks like OpenStack with zero packet fragmentation.
> 5. When Server 1 receives the packet, two great things happen automatically:
>    - **Priority follows the request:** Even if Server 1 is busy running heavy background batch jobs, it immediately gives the Payments request priority on CPU and disk queues.
>    - **Zero cross-tenant leaks:** If Payments on Server 1 just crashed and its port was recycled by another app, the version tag won't match — Server 1 immediately rejects the stale packet in microseconds and Server 2 transparently retries the new healthy instance.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-plex-lexwire-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-plex-lexwire-light.svg">
  <img alt="Diagram illustrating the Web Frontend on Server 2 connecting to Payments Service on Server 1 via LexWire: built-in 4 KiB routing table, 16-byte priority and version tag, OpenStack-safe packet sizing, and instant stale-version rejection" src="../../docs/charts/lexkernel-plex-lexwire-light.svg">
</picture>

---

### 4. Surviving a dead server in milliseconds (with zero lost data)

Most orchestrators treat every app the same way during a network hiccup — either killing healthy stateless services unnecessarily, or worse, accidentally starting a second database primary while the old one is still writing ("split-brain").

LexPlex asks you to pick one of **two clear rules per service**:
- **Keep serving (`Survive`) — for stateless web apps and caches:** If a server temporarily loses contact with the rest of the cluster, its stateless apps **stay up and keep serving** instead of being needlessly killed.
- **Strict single-writer (`FenceOnLeaseExpiry`) — for databases and ledgers:** The active primary mirrors every write to a hot standby on another server before saying "OK" to the caller, and holds a short 250 ms lease renewed by the cluster every 50 ms.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-plex-failover-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-plex-failover-light.svg">
  <img alt="Timeline diagram showing zero-split-brain hard failover after killing Server 1: 250 ms lease + 20 ms guard band followed by 2-4 ms in-memory promotion on Server 2 with 0 lost commits" src="../../docs/charts/lexkernel-plex-failover-light.svg">
</picture>

- **Zero split-brain guaranteed:** If the primary gets cut off from the cluster, it stops itself *before* its lease expires. The surviving servers wait out the remaining lease plus a 20 ms safety buffer, then promote the hot standby in **2 to 4 milliseconds** — with its memory already warm.
- **A primary that stops itself hands over:** if its server only stalled, the others may still hear it and see nothing wrong. So once the primary's process has ended, its server tells the leader, and the leader promotes the standby then. It asks again until the catalog shows the change.
- **A limit:** if the standby cannot take over at that moment, the service is down. The primary is not started again. The leader prints an `ALERT`, sends a `SERVICE_DOWN_NO_STANDBY` syslog event and lists the service in `/status` and `lexctl status`; the standby is made primary as soon as it answers. A primary that only crashes, while its server stays up, is still not replaced: deploy it again.
- **Proven live under a simulated power loss:** In our automated 3-server test, we abruptly hard-killed Server 1's entire virtual machine mid-traffic. Server 2 took over in **2–4 ms** and incoming traffic switched automatically with **zero lost acknowledged transactions**.
- **Optional compiler safety check:** For custom stateful services written in Lexell, a `--deterministic` compiler flag catches accidental hidden randomness, wall-clock reads, or raw threads at build time so primary and standby always stay byte-for-byte in sync.

---

### 5. Fleet-wide kernel upgrades without reboots (and automatic rollback)

Patching a Linux fleet normally means draining traffic off one machine at a time, rebooting it, waiting minutes for it to come back, and hoping nothing breaks.

LexPlex rolls out kernel security updates across the cluster **without rebooting a single server or dropping a single connection**:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-plex-canary-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-plex-canary-light.svg">
  <img alt="Flowchart showing cryptographic signature verification, 1.7 ms live canary hot-swap on Server 1, healthy fleet rollout across remaining servers, or automatic 1.6 ms rollback and rollout abort on fault detection" src="../../docs/charts/lexkernel-plex-canary-light.svg">
</picture>

- **Cryptographically signed updates only:** Every kernel upgrade must carry a valid operator signature verified against root keys kept strictly in memory (never written to disk). Unsigned or tampered images are rejected immediately with `403 Forbidden`.
- **One canary server first:** LexPlex live-upgrades **Server 1 first** in **~1.7 milliseconds** while active traffic keeps flowing (**zero dropped requests, zero app restarts**).
- **Automatic rollback if anything goes wrong:** After the canary swaps, LexPlex watches its built-in fault recorder. If the new kernel triggers an error, Server 1 **automatically reverts to the previous kernel in ~1.6 ms** and cancels the rollout — so the rest of the cluster is never even touched.

---

## Encrypted control traffic: on and off

**A new cluster requires it** (`lexctl admin keygen` writes `control=required` into each
node's configuration). Deploys, secrets, logs, exec and everything the nodes say to each
other are encrypted. In clear a node answers `GET /health` and `GET /metrics` only, so
`curl` and an `lexctl` from before encrypted sessions are refused. A cluster that was
upgraded from an older version does not require it until you say so.

**What people need.** A team needs `cluster.pub` once, from the operator: put it beside the
team key or at `~/.lex/cluster.pub` (`lexctl admin keygen --team` writes it there). `lexctl`
never takes it from the node it is checking. An operator's own key is enough.

```bash
lexctl admin control status         # required or not; each node: sealed, off or pending; its mesh
lexctl admin control require        # turn it on (every node upgraded, and the mesh on)
lexctl admin control allow-clear    # turn it off: clear requests are taken again
lexctl admin control off 2          # except node 2 only, the rest stays required
lexctl admin control on 2           # end that exception
```

On a node's console, `lexplex ctl control <the same words>` does the same. These changes
are made on an encrypted session, never with `--clear`, and need a Raft majority.

**Turning it on in an upgraded cluster.** Upgrade every node, then every client, and hand
out `cluster.pub`. Then `lexctl admin control require`. It is refused, naming the nodes,
while one of them cannot comply. Add `control=required` to each node's configuration too: a
node that is wiped and joins again then requires it from its first second.

**A node that cannot comply** (to be rolled back to an older `lexplex`, or one whose
encrypted calls fail):

1. `lexctl admin control off <node>`. Its control traffic with the others, both ways, is
   in clear from then on; all other traffic stays as it was. Do this **before** a roll
   back: an older node that the others still expect to be encrypted is not heard.
2. Only if its sealed data traffic fails too (a `lexplex` from before the mesh):
   `lexctl admin mesh off <node>`, which is refused without step 1.
3. When it is upgraded again: `lexctl admin mesh on <node>` if you did step 2, then
   `lexctl admin control on <node>`.

While a node is off, someone on the network can read what it and the others say to each
other, secrets sent to services on it included. Keep it short. Session tokens are not
taken in clear even then.

**Rolling every node back** to a version from before this: run `control allow-clear` first,
and `control off` for each node that you roll. If an older node has become the leader, it
does not know these commands: restart it so that another one leads.

---

## Metrics, Audit Trails & Enterprise Monitoring

Instead of installing separate metrics exporters, log shippers, and security agents on every server, LexPlex plugs straight into the monitoring tools you already run — with **zero extra agents and zero disk overhead**:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-plex-observability-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-plex-observability-light.svg">
  <img alt="Diagram showing live kernel counters, fault snapshots, and cluster state flowing directly through lexplex into Prometheus/Grafana and Splunk/Datadog/Elastic with zero sidecar agents" src="../../docs/charts/lexkernel-plex-observability-light.svg">
</picture>

- **Prometheus & Grafana (`GET /metrics`):** Every server exposes standard metrics out of the box — live CPU load, zero idle wakeups, fault counts, cluster consensus health, DNS queries/hits, `LexCAS` chunks & GC savings, auth rejections, and kernel upgrade/rollback totals.
- **Enterprise security & audit logs (Syslog):** Streams structured alerts straight to Splunk, Datadog, or Elastic whenever an unsigned API call or kernel image is blocked (`AUTH_REJECT`), a live upgrade succeeds, or a faulty canary triggers an automatic rollback.
- **Bare-metal ready out of the box:** Runs identically on physical servers over Intel `e1000e` / I225/I226 `igc` Ring-3 NIC drivers and per-core NVMe SSDs, with CMOS RTC + built-in SNTP clock discipline and zero-`virtio` provisioning (`lexinit`).

---

## Try it yourself

```bash
# A 3-node cluster on your own machine (Linux with KVM, no root), with a demo web
# service and database that you can reach with curl and psql
lexell/kernel-poc/scripts/lexplex-dev start
lexell/kernel-poc/scripts/lexplex-dev demo

# Run all 12 live multi-VM LexPlex cluster tests + 1,000-run Raft fuzz (Gates 47–52, 56–57, 59, 61–62)
python3 lexell/kernel-poc/tests/test_lexplex_3node.py

# Run zero-virtio bare-metal NVMe + IOMMU e1000e L2 bridge + GARP + SNTP test (Gate 60)
python3 lexell/kernel-poc/tests/test_bare_metal.py
```

*Want the full low-level protocol, byte layout, PQC/multi-team spec, and bare-metal plan? See [LexPlex Engineering Specification](LEXPLEX_PLAN.md) · [Hybrid PQC, Multi-Team Enclaves & `lexctl` Spec](LEXPLEX_PQC_TEAMS_DX.md) · [Bare-Metal Bring-Up Plan](BARE_METAL_BRINGUP_PLAN.md) · [Zero-Downtime Reliability & Live Hot-Swap](RELIABILITY_AND_HOTSWAP.md) · [Verification & Live KVM Gate Matrix](VERIFICATION_AND_GATES.md)*
