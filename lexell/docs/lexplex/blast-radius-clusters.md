# Blast-Radius Cluster Sizing & Horizontal Multi-Cluster Scaling

*[← Back to LexPlex Overview](../../../LEXPLEX.md) · [LexKernel Overview](../../../LEXKERNEL.md)*

A common question from engineers used to 500-node Kubernetes fleets is: *"Why cap a single LexPlex cluster at 16 servers?"*

Because **a cluster is a failure domain, not an inventory spreadsheet**. Hyper-scale cloud providers and decades of fault-tolerant mainframe clustering learned that stretching one tightly coupled consensus control plane across hundreds of hosts turns rare control-plane bugs, certificate expiry mistakes, or bad config pushes into catastrophic, company-wide outages.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-clusters-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-clusters-light.svg">
  <img alt="Side-by-side architecture comparing a 500-node shared-fate monolithic Kubernetes cluster against independent 3-to-16-server LexPlex clusters behind a standard external load balancer" src="../charts/lexkernel-plex-clusters-light.svg">
</picture>

---

## 1. The Capacity Math: How Big Is One 16-Server LexPlex Cluster?

Modern x86-64 servers are vastly denser than the 4-core cloud VMs Kubernetes was originally designed around:

- **Compute & RAM in one 16-node rack:** Sixteen modern 1- or 2-socket x86-64 blades (`64–256` cores and `512 GiB – 2 TiB` RAM each) pack **1,024 to 4,096 CPU cores** and **8 to 32 TiB of RAM** in a single top-of-rack switch domain.
- **2× effective utilization multiplier:** Because [LexKernel](../lexkernel/sla-scheduling.md) enforces end-to-end WLM SLA priority all the way to 25% reserved NVMe slots and has zero internal spinlocks, nodes can run safely at **80–90% utilization** without tail-latency collapse — doing the work of a 30-to-40-node Linux fleet that has to autoscale at 50%.
- **Bounded O(1) data structures:** Keeping $N \le 16$ lets `lexplex` maintain fixed, lock-free memory tables (`16.5 MiB` live KVM daemon RSS incl. PQC & control-plane sealing), 10 ms authenticated full-mesh gossip (`15` tiny `84 B` `HMAC-SHA-384` UDP peers = `< 130 KB/s` wire traffic), `4–8 ms` Raft elections, and `< 4 ms` cross-node container chunk distribution.

---

## 2. Why At Least 3 Servers?

- **Quorum majority (`2 of 3` or `3 of 5`):** Surviving an abrupt host power loss or asymmetric switch partition without split-brain requires an odd quorum of at least 3 nodes so an isolated minority (`1 of 3`) deterministically self-fences before its `250 ms` lease expires.
- *(For single-machine deployments or dev laptops, run [LexKernel](../../../LEXKERNEL.md) standalone with Tandem-style cross-core Shadow Process Pairs, then graduate seamlessly to a 3-node LexPlex cluster when adding hardware redundancy.)*

---

## 3. Scaling to Hundreds or Thousands of Servers: Multi-Cluster Architecture

When your fleet grows beyond 16 servers (`> 2,000–4,000` cores), you scale horizontally by running **independent 3-to-16-node LexPlex clusters** side by side:

1. **Zero shared control-plane fate:** Cluster A and Cluster B run completely independent `lexplex` Raft quorums, independent `LexCAS` chunk stores, and independent canary kernel rollouts.
2. **Standard external routing:** Place standard stateless L4 load balancers, BGP anycast, or DNS Geo/Weighted routing in front of clusters (`LexIngress` exposes standard health endpoints and Prometheus `/metrics` on every cluster).
3. **Shard or replicate data cleanly by cluster:** Partition tenants or shards across clusters (cluster-per-shard / cluster-per-region), or stream asynchronous cross-cluster database read replicas over standard PostgreSQL/LexDB wire protocols.
4. **Canary at the cluster level too:** Roll out major application or infrastructure changes to Cluster A (affecting at most $1/K$ of traffic) before promoting across Clusters B..K.

---

## 4. Trade-Offs & Boundaries

- **No single `kubectl get pods --all-namespaces` across 500 hosts:** Managing 10 clusters of 16 servers means pointing `lexctl` at the target cluster endpoint (or viewing all clusters unified in your existing Prometheus/Grafana dashboard, which scrapes every cluster's `/metrics` natively) — an explicit trade of convenience-monolith coupling for hard blast-radius isolation.

---

*Return to: [LexPlex Overview](../../../LEXPLEX.md) · [Developer Experience, `lexctl` & Multi-Team Enclaves](developer-experience-and-teams.md) · [Verification & Live KVM Gate Matrix](../lexkernel/verification-and-gates.md)*
