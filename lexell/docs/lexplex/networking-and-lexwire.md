# Built-In DNS, Zero-Overlay Routing & Cross-Server Priority (`LexWire`)

*[← Back to LexPlex Overview](../../../LEXPLEX.md) · [LexKernel Overview](../../../LEXKERNEL.md)*

Standard Kubernetes service networking routes every packet through a maze of `veth` virtual pairs, Linux bridges, CNI VXLAN/Geneve encapsulation, thousands of `iptables`/`nftables` rules, CoreDNS pods, and Envoy sidecar proxies. Beyond adding latency and memory overhead on every node, **priority context is lost on the wire**: when a latency-critical checkout request arrives at a server running background batch jobs, it competes blindly in the same socket and disk queues.

**`LexWire`** replaces CNI overlays, CoreDNS, `kube-proxy`, and Envoy with **Raft-persisted Auto-VIPs**, a **`~1.7 ms` local UDP `:53` DNS responder**, an **O(1) lock-free kernel VIP routing table**, and a **16-byte OpenStack-safe packet header** that carries end-to-end SLA priority and placement generations across hosts.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-lexwire-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-lexwire-light.svg">
  <img alt="Web Frontend on Server 2 connecting to Payments Service on Server 1 via LexWire: built-in O(1) routing table, 16-byte priority and version header, OpenStack-safe packet sizing, and instant stale-version rejection" src="../charts/lexkernel-plex-lexwire-light.svg">
</picture>

---

## 1. Stable Auto-VIPs & `~1.7 ms` Embedded DNS (`*.lex`)

Unmodified Linux and Lexell applications need zero custom SDKs or hardcoded IPs:

1. **Raft-persisted Auto-VIPs (`100.64.0.10/10`):** When you deploy a service (`payments`) without specifying an IP, Raft deterministically allocates a permanent cluster Virtual IP (e.g., `100.64.0.10`) that persists across restarts, reschedules, and version rollouts.
2. **Per-container `/etc/resolv.conf` & local UDP `:53` DNS:** `lexplex` automatically injects DNS configuration into every container rootfs and runs an in-memory RFC 1035 UDP `:53` responder on every node. Standard `getaddrinfo()` queries for **`payments.lex`**, **`payments.svc.lex`**, or short **`payments`** resolve locally in **`~1.7 ms`** (`A`/`AAAA` `NOERROR` and clean `NXDOMAIN` on unknown names, exported via `lexplex_dns_*` Prometheus counters).

---

## 2. Lock-Free O(1) Kernel VIP Routing & Bare-Metal `GARP`

When an application calls `connect(100.64.0.10:8080)`:

- **Per-core O(1) `1,024`-VIP hash table (`VipRoutePage`):** Updated atomically by `lexplex` without locks, each CPU core looks up the VIP in an O(1) `2,048`-slot open-addressed table supporting **1,024 cluster VIPs** and up to `512` concurrent TCP sockets per core (`32,768`/blade).
- **Live WLM load-aware selection:** Using 10 ms in-memory gossip telemetry (per-core CPU busy cycles + free NVMe/VirtIO DMA headroom), the kernel steers new connections to the healthiest, lowest-latency replica across the cluster while preserving logical `getsockname()` semantics for the app.
- **North-South `LexIngress` & Gratuitous ARP (`GARP`):** External traffic enters through `LexIngress` and steers directly to the optimal node/core. On physical bare-metal switches, VIP failovers immediately transmit 3× Gratuitous ARP (`SIOCLEXGARP`) announcements so top-of-rack L2 MAC tables update in milliseconds without BGP complexity.

---

## 3. The 16-Byte `LexWire` Header: Cross-Host SLA & Zero Stale-Port Leaks

Before an East-West packet leaves the source kernel, LexKernel prepends a compact **16-byte `LexWire` header** and clamps cluster TCP `MSS = 1360` (`1,416` bytes total — safely below `1,442`-byte OpenStack VXLAN cloud MTUs so **zero IP fragmentation** ever occurs):

| Header Field | What It Prevents / Unlocks |
|---|---|
| **`qosClass` + `enclaveId`** (plus IP `TOS 0xB8`) | **Defeats cross-server priority inversion:** Even if physical or cloud switches strip DSCP bits — and even if the destination server is saturated with `QOS_BATCH_BG` disk compaction — the receiving kernel immediately schedules the request in its `QOS_LATENCY_SLA` run ring with access to the **25% reserved SSD DMA slots**. |
| **`targetServiceId` + `generation`** | **Eliminates cross-tenant recycled-port leaks:** If a target container crashed milliseconds ago and its ephemeral port was reused or promoted, `header.generation != local.generation`. The destination kernel rejects the stale packet in microseconds with `LEXWIRE_STALE_ROUTE` (`0` payload bytes leaked), and the caller transparently retries the updated placement. |

---

## What the Kernel Refuses After a Change, and From Outside

- **Connections that a rule change forbids are closed.** When the VIP table, `allow_from`,
  `egress` or `ingress_from` changes, each node looks its established TCP connections over and ends
  those that a new `connect` would refuse: both ends get a reset, and every later call reports
  `ECONNRESET`. A connection whose replica only left the table, or whose service was redeployed
  elsewhere, is left alone. The node's own connections are never closed.
- **A service hears no strangers over UDP.** A datagram from outside the cluster reaches a
  service's socket only if the socket is connected to the sender, or has sent to that address and
  port in the last 180 seconds. This holds for IPv4 and IPv6, with or without a zone list. A socket
  remembers the last 170 destinations it has sent to outside. Replies to DNS queries and other
  requests arrive as before, and so does UDP between services through VIPs. A UDP server that must
  be reached first from outside cannot be run as a service yet.

---

## 4. Trade-Offs & Boundaries

- **L4 socket-level load balancing vs. L7 envoy rewrites:** `LexWire` operates at L4 TCP/UDP socket speed in O(1) with zero proxy copies. If your architecture relies on regex URL path rewriting, L7 header mutation, or gRPC transcoding at the mesh layer, run a dedicated stateless HTTP router service (`httpd.lxl` or standard proxy) at the edge rather than paying a sidecar proxy tax on every internal hop.

---

## 5. Verified Live Telemetry (Gates 48, 52, 58B & 60)

- **Gate 48 (`LexWire` QoS & Stale Generation Fence):** `224/224` valid `LexWire` frames (`MSS <= 1360`, `qos=1`, `TOS 0xB8`) propagated under heavy `QOS_BATCH_BG` saturation; stale `gen=1` packets deterministically rejected via `LEXWIRE_STALE_ROUTE` (`0` bytes leaked).
- **Gate 52 (Auto-VIP & `:53` DNS):** Unmodified dynamic `glibc` client (`hosts: dns` only) resolved `payments.lex`, `payments.svc.lex`, and `payments` via `getaddrinfo()` in **`1.71 ms`** and completed cross-node `LexWire` RPC (`PAYMENT_OK`).
- **Gate 58B (16-vCPU Scale):** Verified **`331` concurrent TCP sockets** across **`512` live VIP routes** over `LexWire` on a `16-vCPU` SMP guest in **`0.87 s`** (`0` leaked frames).

```bash
python3 lexell/kernel-poc/tests/test_lexplex_3node.py
python3 lexell/kernel-poc/tests/test_server_software.py
```

*Next: [Embedded Raft Control Plane, Dynamic 3..16 Scaling & Zero-Trust Security →](control-plane-and-security.md)*
