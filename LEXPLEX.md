# LexPlex

**Mainframe-grade zero downtime across a cluster of servers — without Kubernetes, Docker, or a dedicated platform team.**

Most teams move from one server to a cluster for one simple reason: **they want their business to stay online when hardware fails or software needs updating.**

Yet today's standard cluster stack — Docker, Kubernetes, `etcd`, virtual networks, and sidecar proxy servers — charges an enormous operational tax and *still* falls short of true zero downtime:

- **Server crashes still cause visible outages** — when a machine loses power, users wait **10 to 45 seconds** while the cluster notices and cold-boots replacement containers elsewhere.
- **OS security updates still require maintenance windows** — patching a server's operating system means draining traffic, rebooting, and waiting minutes per machine.
- **The management stack eats your servers** — burning **1.5 GB or more of memory on every machine** and wearing out solid-state drives with constant heartbeat writes before you run a single line of business code.
- **One bad cluster update can take down everything** — putting hundreds of servers under one giant cluster control plane means a single bad configuration push can trigger a company-wide outage.

**LexPlex** replaces that entire stack with **one small binary (`2.4 MB` `-Os --strip`, `16.5 MiB` live KVM RSS — ~75–90× smaller than Kubernetes + `etcd`)**, built to pair with [LexKernel](LEXKERNEL.md). Inspired by five decades of fault-tolerant mainframe engineering, it delivers **2-to-4-millisecond failover when a server loses power**, **zero-reboot post-quantum signed OS security updates across your fleet**, **4-millisecond app deployments**, and **mandatory post-quantum cryptography (`Ed25519 + ML-DSA-87`, `X25519 + ML-KEM-1024`, CNSA 2.0 ready)** out of the box — while running your existing Linux software (Go, PostgreSQL, Node.js, Python, C/C++) unchanged.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-plex-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-plex-light.svg">
  <img alt="LexPlex cluster overview: 2-4 ms zero-loss failover, 1.7 ms zero-reboot OS updates, 4 ms deduplicated deploys, built-in DNS and priority routing, in a single 2.4 MB / 16.5 MiB RSS control plane" src="lexell/docs/charts/lexkernel-plex-light.svg">
</picture>

---

## 1. Zero downtime when a server loses power (2–4 ms recovery, zero lost data)

**The problem today:** When a server abruptly loses power or a network cable fails, conventional orchestrators take 10 to 45 seconds to detect the failure and restart containers on another machine. Worse, during a network hiccup, two servers can accidentally both act as the active database ("split-brain") and corrupt customer records — or the cluster overreacts and kills healthy stateless web servers unnecessarily.

**How LexPlex solves it:** Every service follows one of two clear rules:
- **Databases and ledgers keep a live hot standby** synchronized on a second server under a strict 250-millisecond safety lease. If the primary server dies — even from an instant power cut — the backup server is already warm in memory and takes over in **2 to 4 milliseconds**, with **zero lost acknowledged transactions** and zero chance of two primaries writing at once.
- **Stateless websites and APIs stay online** and keep serving requests even if their server temporarily loses contact with the rest of the cluster.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-plex-failover-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-plex-failover-light.svg">
  <img alt="Timeline of an abrupt server power loss: short safety lease expires, warm backup server takes over in 2-4 ms with zero lost transactions" src="lexell/docs/charts/lexkernel-plex-failover-light.svg">
</picture>

→ *How it works under the hood:* **[Millisecond Hot-Standby Failover, Safety Leases & Network Split Policies](lexell/docs/lexplex/failover-and-partitions.md)**

---

## 2. Security-patch your entire fleet without rebooting (with automatic rollback)

**The problem today:** Applying an operating-system security patch across a cluster normally means draining live users off one machine at a time, rebooting it, waiting minutes for databases and caches to warm back up, and hoping the update doesn't break anything in production.

**How LexPlex solves it:** Together with [LexKernel](LEXKERNEL.md), LexPlex applies **post-quantum cryptographically signed** OS kernel updates (`Ed25519 + ML-DSA-87` by default, or pure `ML-DSA-87` in `cnsa2-strict` CNSA 2.0 mode, over `SHA-384`) **live, in ~1.7 milliseconds, with zero reboots and zero dropped user connections**. It upgrades **one "canary" server first** while live traffic keeps flowing, and watches the built-in fault recorder: if the new OS version triggers even a single isolated error, that canary server **automatically reverts to the previous OS in ~1.6 milliseconds** and cancels the rollout before any other server in your cluster is touched.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-plex-canary-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-plex-canary-light.svg">
  <img alt="Canary OS rollout: verify post-quantum operator signature (Ed25519 + ML-DSA-87), live-upgrade Server 1 in 1.7 ms with zero dropped traffic, continue across cluster or auto-revert in 1.6 ms on fault" src="lexell/docs/charts/lexkernel-plex-canary-light.svg">
</picture>

→ *How it works under the hood:* **[Zero-Reboot Canary OS Rollouts, CLI & Agentless Monitoring](lexell/docs/lexplex/fleet-upgrades-and-ops.md)**

---

## 3. Deploy apps in 4 milliseconds — without bloated Docker images

**The problem today:** Docker packages every app together with a full copy of its Linux system libraries into a `100–500 MB` compressed archive. Even when 30 services on the same machine use the exact same standard libraries, each container downloads, unpacks, and loads duplicate copies into memory — turning small updates into slow deployments and wasted RAM.

**How LexPlex solves it:** LexPlex runs your existing OCI/Docker container filesystems **unchanged** — preserving standard Linux paths like `/usr/bin/node`, `/usr/lib/libc.so.6`, and `/app/server.js` — without tarballs, Docker, or `overlayfs`. It splits files into reusable 64 KB building blocks verified with post-quantum-strength **`SHA-384`** digests (enforced under `cnsa2-strict` CNSA 2.0 mode), hardlinks each container's directory tree to the single shared copy on disk, and isolates the container inside its own `chroot` root (the only caveat vs. Docker is that the container root is read-only, while `/tmp` and data paths are writable). Because containers share the exact same underlying files on disk, shared libraries are loaded into RAM **once** and mapped read-only across every container. In live tests with standard Linux applications, **99.5% of files were already shared**: deploying a second service transferred just **17 KB**, started in **4 milliseconds**, and each extra running Linux container added only **`636 KB` of memory** (`444 KB` across teams) — with automatic garbage collection that preserves rollback history.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-plex-oci-vs-lexcas-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-plex-oci-vs-lexcas-light.svg">
  <img alt="Comparing traditional Docker/OCI containers against LexCAS 64 KiB SHA-384 deduplicated chunks: 4 ms warm deploy and 636 KB per extra running container" src="lexell/docs/charts/lexkernel-plex-oci-vs-lexcas-light.svg">
</picture>

→ *How it works under the hood:* **[Deduplicated Linux Containers, Memory Sharing & Multi-Tenant Isolation (`LexCAS`)](lexell/docs/lexplex/containers-and-lexcas.md)**

---

## 4. Automatic service discovery & fast user responses under heavy load

**The problem today:** Letting one microservice talk to another in Kubernetes drags in extra DNS clusters, virtual network overlays, thousands of firewall rules, and "sidecar" proxy servers attached to every app. Worse, when an urgent customer checkout call lands on a server that is busy running a background batch report, the urgent request gets stuck waiting in line.

**How LexPlex solves it:** Service discovery and routing are built straight in. Deploy a service named `payments`, and every app in the cluster can immediately connect to **`payments.lex`** using standard network code — resolved locally in **~1.7 milliseconds** with **zero proxy sidecars or virtual network layers**. LexPlex spreads new connections over a service's replicas and tags network packets with their **priority level**, so urgent user requests jump ahead of background batch work even across different machines.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-plex-lexwire-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-plex-lexwire-light.svg">
  <img alt="Web Frontend on Server 2 calling payments.lex on Server 1: built-in DNS, routing to a running replica, and cross-server priority preservation" src="lexell/docs/charts/lexkernel-plex-lexwire-light.svg">
</picture>

→ *How it works under the hood:* **[Networking: Who Can Reach What, DNS, Encryption and `LexWire`](lexell/docs/lexplex/networking-and-lexwire.md)**

---

## 5. ~16.5 MiB of cluster overhead — and zero background disk wear

**The problem today:** Cluster databases like `etcd` and Kubernetes agents consume over a gigabyte of RAM per machine and constantly write "I'm still alive" heartbeats to your solid-state drives — wearing out hardware and taking full seconds to elect a new leader when a node drops.

**How LexPlex solves it:** LexPlex separates **permanent cluster settings** from **live health metrics**. Only real changes — like deploying an app or adding a server — are written to disk. Live CPU load and disk headroom are broadcast purely in memory every 10 milliseconds (**zero idle disk writes**, authenticated with rotating `HMAC-SHA-384` tags). If the lead server fails, remaining servers elect a new leader in **7 to 8 milliseconds**, clusters grow or shrink online from 3 to 16 servers without downtime, and **mandatory post-quantum cryptography** (`Ed25519 + ML-DSA-87` signatures, `X25519 + ML-KEM-1024` + `AES-256-GCM` server-to-server transport, plus a one-switch `cnsa2-strict` CNSA 2.0 mode) protects every node, kernel rollout, and API call.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-plex-raft-compare-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-plex-raft-compare-light.svg">
  <img alt="Comparing Kubernetes + etcd (1.2-1.5 GB RAM, 1-3 second elections) against LexPlex (16.5 MiB live KVM RSS, 4-8 ms election, zero idle disk writes)" src="lexell/docs/charts/lexkernel-plex-raft-compare-light.svg">
</picture>

→ *How it works under the hood:* **[Embedded Raft Control Plane, Dynamic 3..16 Scaling & Post-Quantum Security](lexell/docs/lexplex/control-plane-and-security.md)**

---

## 6. Contained blast radius: scale safely with independent 3-to-16-server clusters

**The problem today:** Many organizations put hundreds of machines into one giant cluster because creating and managing clusters is painful. When that single shared control plane hits a bug or receives a bad configuration push, the entire fleet fails together.

**How LexPlex solves it:** LexPlex groups servers into **independent clusters of 3 to 16 servers**. Modern hardware is remarkably dense — 16 two-socket servers pack **2,000 to 4,000+ CPU cores and tens of terabytes of RAM**, and because [LexKernel](LEXKERNEL.md) runs safely at high CPU utilization, one 16-server cluster handles workloads that often take twice as many Linux machines. When you outgrow 16 servers, you run **multiple independent LexPlex clusters** side by side behind a standard load balancer: because clusters share zero management state, a problem in Cluster A can never touch Cluster B.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-plex-clusters-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-plex-clusters-light.svg">
  <img alt="Contrasting a 500-server monolithic Kubernetes cluster with shared fate against independent 3-to-16-server LexPlex clusters behind a standard load balancer" src="lexell/docs/charts/lexkernel-plex-clusters-light.svg">
</picture>

→ *How it works under the hood:* **[Blast-Radius Cluster Sizing & Horizontal Multi-Cluster Scaling](lexell/docs/lexplex/blast-radius-clusters.md)**

---

## 7. Developer experience, multi-team autonomy & `lexctl` — zero sidecars, zero `iptables`

**The problem today:** Letting multiple product teams (`payments`, `checkout`, `risk`) share a cluster safely usually forces developers to maintain Dockerfiles, Helm charts, `NetworkPolicy` firewall YAML, Vault sidecars, and separate `kubectl`/`docker` toolchains — and one misconfigured rule can still expose an internal database.

**How LexPlex solves it:** Central IT signs a **post-quantum (`Ed25519 + ML-DSA-87`) `TeamGrant`** giving each team its own memory cap, replica limit, QoS ceiling, and allowed cross-team connections. From there, product teams ship Go, Node.js, PostgreSQL, or native Lexell services in 3 commands using a plain 10-line `lex.yaml` and **`lexctl`**:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-plex-devflow-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-plex-devflow-light.svg">
  <img alt="Developer workflow from local Linux/macOS build through lex.yaml and lexctl up SHA-384 delta push to live 4 ms deploys and team-scoped status, top, logs, exec, and secrets" src="lexell/docs/charts/lexkernel-plex-devflow-light.svg">
</picture>

- **Fail-closed kernel isolation:** Every team service gets scoped DNS (`ledger-db.payments.lex`, `authorizer.payments.lex`) and Ring-0 O(1) bitmask checks. Another team cannot connect until the service's owner lets it in (`visibility` or `allow_from`) and the caller's `TeamGrant` allows it; until then the call fails immediately in the kernel with `-EACCES` — with **zero sidecars and zero firewall rules**.
- **Shared RAM, private secrets:** Teams still share read-only runtime libraries in RAM (**`444 KB`** incremental RAM per extra container across teams) while per-team secrets stay AES-256-GCM encrypted in Raft and mounted read-only (`0400`) exclusively into the owning team's containers.
- **Native developer SDK & CLI:** `lexctl` provides `up`, `import oci`, `status`, `top`, `logs`, `exec`, `secret`, `rollback`, `quota`, and `admin` workflows, while `lexrun` and `import "lexkernel"` unlock WLM enclaves, verified chained I/O, and zero-copy grants with automatic POSIX fallback on developer laptops.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-plex-teams-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-plex-teams-light.svg">
  <img alt="Multi-team enclaves showing Central IT signed TeamGrants, payments team running Go authorizer and private PostgreSQL ledger-db, checkout team running Node.js allowed to authorizer and blocked in Ring 0 with -EACCES from ledger-db" src="lexell/docs/charts/lexkernel-plex-teams-light.svg">
</picture>

→ *Full developer walkthrough & examples:* **[Developer Experience, `lexctl` & Multi-Team Enclaves](lexell/docs/lexplex/developer-experience-and-teams.md)**

---

## 8. A network defined in software, and fair shares between teams

**The problem today:** Network rules live in a separate stack of overlays, firewalls and proxies, and one busy team can take the CPU, disk and network from the others unless somebody tunes limits for every container.

**How LexPlex solves it:** Rules are a few lines in `lex.yaml` and the `TeamGrant`, and each server's kernel enforces them:

- **Private by default:** each service has its own `127.0.0.1`, and other teams cannot connect until the owner (`visibility`, `allow_from`) and their `TeamGrant` both let them.
- **Rules by address:** `egress` limits what a service may reach outside the cluster, `ingress_port` and `ingress_from` say who may come in. The operator names address ranges once, in a zone list. There are no rules by DNS name or HTTP path.
- **Encrypted between servers:** IPv4 TCP and UDP traffic between nodes is sealed. The exceptions include gossip (signed only) and the API port (signed, not encrypted).
- **Shares between teams:** a team's `share` decides who goes first for CPU, disk and network when teams compete, and priority classes order the work within a team. A share is not a speed limit, and it is per server.

→ *How it works under the hood:* **[Networking: Who Can Reach What](lexell/docs/lexplex/networking-and-lexwire.md)** · **[Team Shares: CPU, Disk and Network](lexell/docs/lexplex/team-shares.md)**

---

## At a glance: Kubernetes Stack vs. LexPlex

| What matters in production | Kubernetes + Docker + `etcd` + Envoy | LexPlex (on [LexKernel](LEXKERNEL.md)) |
|---|---|---|
| **Recovery when a server loses power** | 10 – 45 seconds | **2 – 4 milliseconds** (`0` lost committed transactions) |
| **OS kernel security updates** | Drain traffic & reboot every server | **~1.7 ms post-quantum signed live update** (`0` dropped connections, `~1.6 ms` auto-rollback) |
| **Deploying a service update** | Multi-second tarball pull & unpack | **4 milliseconds** (`99.5%` shared-library deduplication) |
| **Extra memory per Linux container** | Tens of MBs of duplicated library RAM | **`636 KB` per extra running container** |
| **Service discovery & routing** | Extra DNS pods, virtual networks & proxies | **Built-in `~1.7 ms` DNS (`*.lex`)** & direct priority routing |
| **Control-plane memory per server** | ~1.2 – 1.5 GB before running any apps | **`16.5 MiB` live KVM RSS** (`2.4 MB` binary, ~75–90× smaller) |
| **Idle background SSD wear** | Continuous heartbeat writes to disk | **Zero idle disk writes** |
| **Monitoring, APM, crashes & logs** | Datadog / Sentry / Loki sidecars & log-scraping agents | **Built-in [LexWatch](LEXWATCH.md)** (zero-agent SMF rings, L4/L7 golden signals, `DAE`/`FFDC`, `zstd`+Bloom logs, Prometheus `/metrics` & OTLP) |
| **Multi-team isolation & PQC** | RBAC + `iptables` + Vault + classical TLS | **Fail-closed Ring-0 VIP ACLs & mandatory Hybrid PQC (`ML-DSA-87` + `ML-KEM-1024`, CNSA 2.0 ready)** |
| **Existing Linux applications** | Native | **Unmodified Linux binaries** (Go, PostgreSQL, Node.js, Python) |

---

## Try it yourself

Every commit automatically tests LexPlex across **1,000 simulated crash and network-split runs** plus **live multi-server virtual machines**:

```bash
# Run all 12 live multi-server LexPlex cluster tests + 1,000-run fault simulation (Gates 47–52, 56–57, 59, 61–62)
python3 lexell/kernel-poc/tests/test_lexplex_3node.py

# Run unmodified Go 1.27, PostgreSQL 18.7, Node.js v26.14 & 16-core routing tests
python3 lexell/kernel-poc/tests/test_server_software.py

# Run bare-metal hardware driver & physical switch failover tests
python3 lexell/kernel-poc/tests/test_bare_metal.py
```

---

## Engineering Deep Dives (Level 2)

For systems and infrastructure engineers who want wire layouts, consensus invariants, multi-tenant isolation rules, and benchmark proofs:

1. **[Millisecond Failover, Safety Leases & Network Split Policies](lexell/docs/lexplex/failover-and-partitions.md)**
2. **[Zero-Reboot Canary OS Rollouts, CLI & Agentless Monitoring](lexell/docs/lexplex/fleet-upgrades-and-ops.md)**
3. **[Deduplicated Linux Containers, Memory Sharing & Multi-Tenant Isolation (`LexCAS`)](lexell/docs/lexplex/containers-and-lexcas.md)**
4. **[Networking: Who Can Reach What, DNS, Encryption and `LexWire`](lexell/docs/lexplex/networking-and-lexwire.md)** · **[Team Shares: CPU, Disk and Network](lexell/docs/lexplex/team-shares.md)**
5. **[Embedded Raft Control Plane, Dynamic 3..16 Scaling & Post-Quantum Security](lexell/docs/lexplex/control-plane-and-security.md)**
6. **[Blast-Radius Cluster Sizing & Horizontal Multi-Cluster Scaling](lexell/docs/lexplex/blast-radius-clusters.md)**
7. **[Developer Experience, `lexctl` & Multi-Team Enclaves](lexell/docs/lexplex/developer-experience-and-teams.md)** · *[Engineering Spec](lexell/kernel-poc/docs/LEXPLEX_PQC_TEAMS_DX.md)*
8. **[LexKernel Overview](LEXKERNEL.md)** & **[Full Verification Matrix (Gates 0–62)](lexell/docs/lexkernel/verification-and-gates.md)**
9. **[LexWatch: Zero-Agent Observability for Linux & Lexell Workloads](LEXWATCH.md)** — split SMF rings, M:N-safe WLM delay attribution, `DAE`/`FFDC` crash deduplication (`lexctl ffdc capture`), Bloom-indexed `zstd` logs, `.eh_frame` profiling, multi-organisation & multi-team encrypted vaults (`lexctl watch`), and live `LexView` triage UI.
