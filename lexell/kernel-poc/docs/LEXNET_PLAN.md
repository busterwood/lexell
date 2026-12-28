# LexNet: review of the proposal, and the Phase 1 plan

Status: design, 2026-12-24, branch `feat/lexnet`. No kernel code changed yet.
Facts marked **(live)** were observed in KVM with `tests/test_lexnet_policy.py`;
everything else is from reading the source at `a25edad8`.

## 1. Verdict

The direction is right and much of it is already built. What is missing is
correct enforcement: tenants can get round the existing Ring-0 fence. Phase 1
therefore starts with one enforcement point and one shared table, then adds
service identity and a private network per service. It does not add a LexRing
transport, because same-node TCP already skips the TCP stack.

| Pillar | Exists today | Gap | Decision |
|---|---|---|---|
| 1. Same-node short-circuit | Yes. A loopback `write` copies straight into the peer's receive buffer, on the same core or across cores; `poll`/`epoll` work | No service or generation check on this path | Keep the transport, add the check |
| 2. VIPs and failover | VIP table, auto-VIPs, DNS, LexWire generation fence, lease failover | Table is loaded on one core only; replica choice is static | Fix in Phase 1 |
| 3. Identity policy | 64-bit team mask per VIP, checked at `connect`/`sendto` | Bypasses (section 2); team granularity only; receiver learns no source identity | Fix, then extend to services |
| 4. Encrypted mesh | Hybrid PQC on the Raft channel. LexWire data is clear text and unauthenticated | All of the data plane | Phase 2, in Ring 3 |
| 5. EDT pacing | QoS byte and DSCP on the wire; unused `pacingRateBps`/`nextPaceTick` fields | No pacing; second virtio TX queue is set up but never used | Phase 3; step 1 built (8) |

## 2. Defects found

A team-2 tenant with `SVC_ISO_NET` ran 15 cases; 9 were wrong. **(live)**

| # | Path | Expected | Got | Cause |
|---|---|---|---|---|
| D1 | IPv6 `[::1]:30007` and `[::1]:9440` | `EACCES` | connected | The native IPv6 branch of `sysConnect` never calls `resolveTenantDst` |
| D2 | IPv4 `127.0.0.1:9442` and `:30007`, from a thread on another core than the socket | `EACCES` | connected | `proxySockConnect` has no policy check |
| D3 | UDP to `127.0.0.1:9441` (gossip), same situation | `EACCES` | delivered | `proxySockSendToUdp` has no policy check; `proxySockSendMsgUdp` reads the same way |
| D4 | An *allowed* VIP from another core, with a shared or its own socket | connects | timed out | The proxy and relocation paths do not resolve VIPs |
| D5 | A *denied* VIP from another core | `EACCES` | timed out | Same as D4 |

D4 affects ordinary multi-threaded clients, not only hostile ones.

Found by reading, not yet reproduced:

- **D6.** `sysSetVipTable` stores the table in the calling core's `CoreNet`.
  No message sends it to other cores.
- **D7.** `setSockLw` refuses socket slots at or above 512, while the socket
  table grows to 2,048-16,384. Its result is ignored, so such a socket runs
  without the LexWire header or generation fence.
- **D8.** The failover path publishes the promoted VIP with
  `ownerTeamId: 0, allowedTeamsMask: 1`, so a team-owned service would refuse
  its own team until something calls `recomputeVipMasksAndApply`.
- **D9.** `lookupVip` takes the highest weight, first entry on a tie. Weights are
  computed only when routes change. With equal weights, every connection from a
  node goes to one replica.
- **D10.** The LexWire stale NACK is unauthenticated. A host on the segment that
  knows or guesses the service id and generation can close connections by
  forging one. (Narrowed on `feat/lexnet`: clear LexWire is taken only from a node
  of the cluster that does not seal. What is left is a forged node address between
  nodes that do not seal: LEXNET_MESH.md.)
- **D11.** Tenants share `127.0.0.1` with the host and each other. A listener on
  a port outside 9440-9442 and 30000-39999 is reachable by every tenant. (With
  Phase 2, 9443 and 9444 are closed too: LEXNET_MESH.md.)
- **D12.** LexIngress (`:9443`) forwards `/ingress/<service>` without checking
  `exposeIngress` or visibility. It runs as the system, which every route mask
  admits, so a private service is reachable from outside over HTTP. An unknown
  service name is sent to an arbitrary VIP instead of being refused.

## 3. Where the proposal conflicts with the code

1. **LexRing is not a socket channel.** It is a per-process submission and
   completion ring with a 2 MiB arena, for block and pipe operations. Binding a
   socket fd to it would add a second data path to `read`, `poll`, `epoll`,
   `SCM_RIGHTS`, fork and socket migration. An unmodified program still makes a
   syscall per operation, so it cannot reach nanosecond transport either way.
   A true zero-syscall path needs an opt-in API in `lib/lexkernel.lxl`.
2. **Sub-10 ms failover is only the last step.** Promotion plus VIP flip is
   documented at 2-4 ms, but a dead node is first waited out for a 250 ms lease
   and 20 ms guard. Faster tables do not shorten that. Shorter leases would, at
   the price of false failovers.
3. **No bulk crypto in Ring 0.** The build fails if the kernel contains any
   XMM/YMM/ZMM instruction, which rules out AES-NI and VAES. The mesh belongs in
   a Ring-3 process on the existing `NetBridge` interface. That ring holds at
   most 16 frames, so it must grow first.
4. **Maglev solves a problem we do not have.** The backend is chosen once, at
   `connect`, and kept in the socket, so scaling never moves a live flow. Weighted
   choice at connect is enough. Maglev is useful only for a stateless ingress.
5. **"Per-core timer wheel" is one core.** Only the core with `net.ready` sends
   to the NIC. Pacing needs one queue there, not a wheel per core.
6. **`(Src, Dst, Port)` needs no hash.** The VIP entry already identifies
   destination and port. A bit per source service in a row owned by that entry
   gives the same answer with one load and no collisions.

## 4. Phase 1 design

### 4.1 One decision, made where the packet or connection is started

New leaf module `kernel/netpol.lxl`, with no dependency on `CoreLocal`:

    NetIdent   { svcSlot: u16, teamId: u16, tenant: bool }
    NetDst     { ip, port, isV6, ip6, serviceId, generation, qosClass, isVip }
    NetVerdict = closed { Allow(NetDst); Deny(i32) }
    fn decide(snap: &NetSnapshot, who: NetIdent, want: NetDst): NetVerdict

Every `connect`, `sendto` and `sendmsg` path calls `decide` after its single read
of the user's address, and uses only the returned `NetDst`.

For a proxied call, the socket's core makes the decision. Checking on the
caller's core and passing the pointer on would read user memory twice, and
another thread could change the address in between. The caller's identity comes
from its `ServiceCtx`, read through `remoteCoreRo(senderCore)` and `callerSlot`.
The caller is parked until the reply, and the context does not change after
spawn, so `FdProxyReqCmd` needs no new fields.

The cross-core loopback connect block exists six times (three in `sysConnect`,
three in `proxySockConnect`). It becomes one function.

### 4.2 One shared, read-only snapshot

`sysSetVipTable` builds one snapshot (routes plus policy rows), then sends a new
`OP_NETPOL_SET` message to each core. Each core stores the pointer in its own
`CoreNet` and acknowledges. The publishing core frees the old snapshot after the
last acknowledgement. This keeps the rule that a core alone writes its state,
and needs no `LOCK` instruction or general RCU. Updates are serialised: a second
one waits until the first is acknowledged.

### 4.3 Service identity

- `ServiceCtx.padTeam` becomes `svcSlot`, a dense number 1-1023 assigned through
  Raft. Slot 0 is the system. The struct does not grow.
- Each route owns a 2,048-bit row of allowed source slots: 256 KiB for 1,024
  routes. `lexplex` compiles rows from `visibility` plus a new optional
  `allow_from: [service]`. Without it, today's team rules apply unchanged. With
  it, the named services replace the team rules, and another team's service is
  still admitted only while its grant is active and permits the target.
- The reserved 16 bits at LexWire offset 6 carry the source slot, so the
  receiver repeats the check at SYN. Until Phase 2 authenticates the header this
  guards against stale tables, not against a hostile machine on the network.
- Bit 15 at offset 6 says that a slot is present, so slot 0 (the system) of an
  upgraded node differs from the 0 that old nodes send. Slot 2047 is a tenant that
  has none (deployed before the upgrade); no row admits it. A receiver drops a SYN
  without the bit for a service that has `allow_from`: only a node older than
  `allow_from` sends one, and it has not checked its caller.
- A slot belongs to a service name for good (`slot/<name>` in Raft), since `lexplex`
  has no way to delete a service. So 1,023 different names is the limit. If deletion
  is added, a freed slot must not be reused until every node has acknowledged a table
  without it.
- An empty `allow_from` admits only the service itself. A rollback keeps `allow_from`,
  `visibility` and the ingress setting of the current route.

### 4.4 A private network per service

Sockets carry their owner's slot, in a side table that grows with the socket
table (this also fixes D7; `TcpSocket` stays at 128 bytes). Listener matching,
bind conflicts and the reuse-port table compare slots, so that:

- `127.0.0.1` and `::1` reach only the service's own listeners;
- two services can both bind port 8080 without a VIP;
- everything else goes through a VIP and therefore through policy.

This is what a network namespace gives, without `veth` or a bridge. Slot 0
behaves as today, so non-tenant programs see no change.

### 4.5 Same-node VIP connections

Before the loopback path is used, the listener's service id and generation must
match the route, as they already must for remote connections. Replica choice
becomes: two random candidates, keep the one with the higher weight, prefer a
local replica on a tie. `lexplex` refreshes weights from gossip once a second.

As built: the two candidates may be the same replica, so even the least loaded of
three does not take everything. A node that is down is skipped while another is up.
The choice is a function of the socket, because a connect looks the route up more than
once. `lexplex` starts `count` replicas on one node, on `targetPort` and the ports after
it, and publishes a route for each; before, only the first got traffic. A replica whose
process has died, or has not started listening yet, still gets its share and refuses it:
`lexplex` has no health check per replica.

### 4.6 Local testing (required by the user, 2026-12-24)

Everything must be testable on one machine, without root or special hardware.
From S1b on, each slice adds simulator cases where the simulator can see it.

**The seams already exist, so no new interface goes into the kernel.**

- *Transport:* `NetBridge` is a frame ring in plain memory. The simulator moves
  frames between the rings of several `CoreNet`s. An abstract `WireTransport`
  would add indirect calls to the packet path, and the kernel forbids function
  pointers in its core state.
- *Clock:* the TCP code reads `net.tick`, a field the caller advances. New code
  takes the time as an argument and never reads the TSC itself.

**Tried:** two unmodified `CoreNet` stacks, compiled with `--kernel --emit-obj`
and linked into an ordinary program over an `mmap` buffer, completed a TCP
handshake at virtual tick 2, in about 1 ms of real time. The simulator uses this
route, so it tests the code generation that ships.

| Workflow | Today | To add |
|---|---|---|
| Deterministic simulator | Raft only (`sim_raft_fuzz.lxl`) | S1b, then VIP and lease flips in S2-S6, mesh in Phase 2, pacing in Phase 3 |
| 3-node cluster | Rootless QEMU cluster and L2 switch, inside a test file | S7: a command that keeps it running |
| Host to VIP | Only per-VM `hostfwd` | S7: a host-side forwarder that skips dead nodes; plain TCP needs S8 |

S7 as built, `scripts/lexplex-dev`: a QEMU process without a machine joins user-mode
networking to the switch. It is the nodes' gateway (10.42.0.1), so they also reach the
internet, and the host's way in, whichever nodes run. Two host ports lead to any node
that answers `/health`. `lexctl` on the host gets the nodes' forwarded addresses in
`$LEX_NODE_MAP`. Starting takes about 8 s.

S8 as built: `ingress_port: N` in `lex.yaml` opens TCP port N on every node, if the
team's grant lists it (`allowed_ingress_ports`), and `lexplex` relays it to the VIP. One
service per port; 9440-9449 and 5140 are refused. `expose_ingress: true` is separate and
is for the HTTP proxy only. The relay tries again when a replica refuses, so a crashed
one does not matter there. The service sees the node's address, not the client's. At most
1,024 relayed connections per node.

Found with it: LexPlex does not start a service again after its node has restarted, or
elsewhere while the node is down (except an active/standby pair). It must be redeployed.

Limits:

- The simulator runs `net.lxl` and `netpol.lxl`, not system calls or cross-core
  messages. D2 to D5 live there, so the KVM probe stays a required gate.
- When a node dies, its established TCP connections die with it. Clients
  reconnect to the same VIP; they do not keep the old connection.
- Pacing must work without NIC launch-time support or multiple queues. It runs on
  the core that owns the NIC (section 3, point 5), not on a wheel per core.

### 4.7 External zones (requested by the user, 2026-12-24)

External addresses get an identity too, and use the same policy engine.

**What exists.** Tenants may connect to any external address. LexIngress is
an HTTP/1.1 proxy that ends the client's connection, holds a reply in 4 KiB, and
has no TLS or plain TCP mode. So no path yet carries an external TCP client, such
as `psql`, to a VIP. That path must be built before inbound zone rules mean
anything for non-HTTP services.

**Identity numbers.** S5 reserves the space, so nothing is renumbered later:

| Slot | Meaning |
|---|---|
| 0 | System. Also what an old node sends in LexWire |
| 1-1023 | Services |
| 1024 | External, unclassified |
| 1025-2047 | External classes |

This replaces the proposed `0 = unclassified` and `65,536+` ranges. Zero already
means system in the kernel, and small dense numbers keep a rule a bit test. A
policy row becomes 2,048 bits.

**Overlaps.** Each address range maps to one *class*: the exact set of tags that
apply, such as {UK, AWS, hosting}. `lexplex` creates a class for each combination
in use and compiles rules on tags into class bits. "UK and not cloud" is then an
ordinary rule and needs no priority numbers. More than 1,023 combinations is a
compile error, not a silent merge.

**Lookup table.** Sorted, non-overlapping ranges, with a 65,536-entry index on 16
address bits (the top 16 for IPv4, the 16 after the `2000::/3` prefix for IPv6),
then a binary search in the bucket. Reasons not to use the proposed structures:

- DIR-24-8 needs at least 32 MiB for IPv4 and does not fit IPv6; the kernel's
  largest block is 2 MiB.
- A radix or ART trie is much more kernel code to verify. The lookup runs once
  per connection, so a few extra memory reads do not matter.

The kernel copies the table in bounded chunks and checks every index and the sort
order before publishing it with `OP_NETPOL_SET`. A malformed table is refused and
the old one stays.

**Outbound.** Each service has up to 16 egress entries: protocol, port range,
allowed classes. `decide` checks them for destinations outside the cluster, on
TCP `connect`, UDP `connect`/`sendto`/`sendmsg`, and ping sockets.

**Inbound.** The check runs at SYN, before SYN cookies and before a socket is
allocated. A denied SYN is dropped without a reply. Established TCP packets match
their socket and are not checked again. UDP, including QUIC, is checked per
datagram: the kernel does not parse QUIC, and the lookup is cheap. The exposed
port identifies the service, which needs an L4 ingress (S8).

**Policy changes.** New rules apply to new connections. An update may also carry
a flag to close established connections that it no longer allows.

**Limits to state in the user docs.**

- A zone is a filter, not proof of identity. Anyone can rent a machine in an
  allowed cloud or use a residential proxy.
- Behind a load balancer, CDN or NAT the source address is the middlebox.
- Tying egress to a DNS name comes later: our responder answers only `.lex`
  names, so it would first have to resolve external ones. TLS SNI is not read in
  the kernel.
- We ship the feed compiler and offline fixtures, not GeoIP or residential-ISP
  data, which is licensed.

**Tests.** Fixtures such as `203.0.113.0/24 -> {UK, residential}` load through the
normal compiler. The simulator checks both directions, overlaps, a table swap
under traffic, and random tables against a plain linear search.

**As built.** Differences from the design above are noted here.

- The operator's list is a text file, one range and its tags on a line
  (`203.0.113.0/24 uk residential`). `lexctl admin zones apply <list>` puts it in
  LexCAS and its hash in Raft; `lexctl admin zones` shows the one in use. At most 62
  tags. IPv6 ranges are `/3` to `/64` within `2000::/3`; other IPv6 addresses are
  unclassified. The addresses of the cluster's nodes are always "inside".
- `lex.yaml`: `egress:` is a list of `{to, proto, ports}`, `ingress_from:` a list of
  terms. A term is tags that must all apply, `!tag` for one that must not, `any`, or
  `unclassified`. An empty `egress:` list keeps the service inside the cluster. A
  term with a tag that a later list lacks matches nothing.
- Rules live in Raft under `net/<service>`. Each node builds its own table and
  numbers its own classes. A node does not start a service before its rules are in
  its kernel, and the deploy fails if that takes over 5 s.
- `kernel/extzone.lxl` holds the table: 1 MiB, plus 64 KiB per 8,192 IPv4 ranges.
  `lexplex` writes it in steps. With 401,408 ranges the longest step holds core 0
  for 0.14 ms. A service's `sendto` costs the same with and without a table.
- From outside, only ingress ports and the node's own sockets answer. A service's
  own port does not, which was open before.
- The HTTP ingress serves all services on one port, so it checks `ingress_from`
  itself and answers 403.
- A team's service cannot connect to a node's ingress ports, which would lead past
  `allow_from`. The failover witness was served there, on 9443. It now has port 9446,
  for the cluster's nodes only: a manifest that names a witness must say `:9446`.

- Established connections that a new rule forbids are always closed, with no flag on
  the update (section 9).

Not built:

- Ingress for UDP. No service gets a datagram from outside unless it asked for it
  (section 9); one with egress rules must be allowed to send there as well.
- Ports 9440-9445 (9445 is LexWire's) stay closed to services at external addresses too.
  30000-39999 are closed only towards a node's address, this node and loopback (and
  the local subnet while no table names the nodes; over IPv6 always the local segment,
  as the table has no IPv6 addresses of the nodes).

## 5. Slices

Each slice is a commit that passes the listed gates.

| Slice | Files | Proof |
|---|---|---|
| S0 (done) | `tests/test_lexnet_policy.py` | Fails today with 9 mismatches |
| S1 (done) One decision point: D1, D2, D3 | `netpol.lxl` (new), `syscall_net.lxl`, `proc.lxl`, `net.lxl`, `verify_abi.py` | Probe IPv6 and proxied denials pass, plus new `sendmsg` cases |
| S1b (done) Simulator (4.6) | `tests/lexnet_sim/` (new), `lexell/tools/gate.sh` | 3 nodes, seeded loss, delay, reordering, partition and crash; same seed gives the same trace; under 1 s; the S1 decision table run through it |
| S1c (done) TCP: no data lost at close, window probes, SYN_RCVD resend and reap, resets | `net.lxl`, `tests/lexnet_sim/` | The six gap cases of the simulator became ordinary cases; 1,000-seed soak |
| S2 (done) Shared snapshot: D4, D5, D6 | `vippub.lxl` (new), `syscall_net.lxl`, `ring.lxl`, `proc.lxl`, `cold.lxl` | Whole probe passes; table swapped in a loop under load, no leaked frames |
| S2, open (done): the node's own IP from other cores | `net.lxl`, `syscall.lxl`, `syscall_net.lxl`, `fdops.lxl`, `proc.lxl`, `ring.lxl` | A process led by a core other than 0 reaches the node's own IP, directly and through a VIP that targets it, and relocates external connects to core 0 |
| S2, open (done): `fork` with threads can hang | `proc.lxl`, `ring.lxl`, `vm.lxl`, `syscall.lxl`, `sched.lxl`, `signals.lxl` | Private futexes keyed by `(tgid, uaddr)`, remote `fork()` serialized onto leader core, PMM/CR3 ownership guard in `resolveCowPage`/`resolveDemandPage` + remote-thread syscall output pretouch preventing AP-core in-place COW corruption |
| S3 (done) Failover ACL and ingress exposure: D8, D12 | `user/lexplex_{conf,runtime,api,ingress,probe}.lxl` | Gate 49b verifies team-owned failover preserves `ownerTeamId`/`allowedTeamsMask`/`exposeIngress` and refuses private `echo-svc` (`403`) and unknown names (`404`) at `:9443` |
| (S3, done) | `user/lexplex_{api,runtime,probe}.lxl` | `/vip/sync` and `/lease/init` persisted in Raft `CAT_SERVICES` (`vip/route/*`, `lease/*`), retried on HTTP fan-out, and reconciled in `syncClusterCatalogToRuntime`; Gate 56 verifies pre-join deploy reconciles VIP + ACL + `exposeIngress` on newly joined Node 3 |
| (S3, done) | `user/lexplex_probe.lxl` | Gate 62b passed 20/20 in a row. Root cause proven: `lexplex`'s native `rt.c` 2 MiB (`512`-page) THP heap chunk faulted in during step 6 + short 100 ms teardown settle, plus one-shot `/vip/sync` causing `ENOTFOUND`. Fixed by warmup + `waitNodeMemSettle` before `baseLive`/`afterLive` and Raft VIP reconciliation. The baseline is still a level that `lexplex`'s heap can pass later (13 to 19 MB from run to run): a failed page check prints what every process of the node holds, then and at the baseline (`/proc-rss`) |
| S4 (done) Socket side table and private loopback: D7, D11 | `net.lxl`, `syscall_net.lxl`, `tcb.lxl`, `proc.lxl`, `fdops.lxl`, `netpol.lxl`, `user/lexplex_dns.lxl`, `tests/test_languages.py` | Two tenants on one port; tenant cannot reach a host listener; 600 sockets with 0 leaked frames; simulator cases + loopback benchmark held |
| S5 (done) Service slots and `allow_from` | `tcb.lxl`, `syscall.lxl`, `netpol.lxl`, `net.lxl`, `vippub.lxl`, `user/lexplex_{conf,api,runtime}.lxl`, `cmd/lexctl.lxl` | Service A allowed, B in the same team refused, on one node and across nodes; also after a rollback (gate 62a); a tenant without a slot is refused |
| S6 (done) Same-node generation check, replica choice: D9 | `net.lxl`, `netpol.lxl`, `syscall_net.lxl`, `syscall.lxl`, `proc.lxl`, `user/lexplex{,_api,_conf,_runtime}.lxl` | Three replicas each get a share; stale generation refused locally |
| S7 (done) Developer cluster and ingress (4.6) | `scripts/lexplex-dev` (new), switch moved out of `test_lexplex_3node.py` | One command starts 3 nodes without root; host `curl` reaches a VIP (`psql` after S8); killing a node leaves new connections working |
| S8 (done) L4 ingress | `user/lexplex_ingress.lxl`, `user/lexplex_api.lxl`, `cmd/lexctl.lxl` | An external TCP client reaches an exposed VIP; an unexposed port is closed |
| S9 (done) External classes: compiler, lookup, both directions (4.7) | `kernel/extzone.lxl`, `user/lexnet_zones.lxl`, `user/lexplex_zones.lxl` (new), `netpol.lxl`, `vippub.lxl`, `syscall_net.lxl`, `net.lxl`, `cmd/lexctl.lxl` | Simulator cases of 4.7; 200,000 ranges loaded; connect cost before and after |

S1 is on `main`. Everything later stays on the branch (section 7).
Regression set: `verify_abi.py`, `test_socket_migration.py`,
`test_net_packet_fuzz.py`, `test_lexplex_3node.py`, and a loopback connect and
round-trip benchmark before and after S1, S2 and S4.

## 6. Later phases

- **Phase 2, mesh. Built on `feat/lexnet` (M2 to M5)**: design and measurements in
  [LEXNET_MESH.md](LEXNET_MESH.md). A Ring-3 process seals what goes between nodes,
  the LexWire header inside, with a replay window; keys are changed in sessions of
  their own that use Raft's handshake, and the list of sealed nodes is in Raft. This
  closes D10 and makes the source slot trustworthy.
- **Phase 3, pacing.** Step 1, urgent data first, is built on `feat/lexnet`
  (section 8). The second TX queue was measured and is not used. Departure times
  for `BatchBg` are not built; the network tick is 1 ms, so finer pacing needs the
  deadline timer.

## 7. Decided

Private loopback (4.4) is the default for tenants with `SVC_ISO_NET` (user,
2026-12-24). A tenant that reached a host service through `127.0.0.1` must use a
VIP instead. There is no opt-out flag.

Egress (user, 2026-12-24): a service that declares no egress rules keeps open
access to external addresses. Once it declares any rule, everything unlisted is
denied (S9).

S1, S1b and S1c are on `main`. Everything after them, all later phases included,
is built on `feat/lexnet` and merged to `main` together when the user says so
(user, 2026-12-24). `main` is merged into the branch regularly until then.

## 8. Phase 3, step 1: urgent traffic while others send in bulk

**Where the time went.** When the card's ring was full, a socket stopped sending
and nothing came back for it before its persist timer: 40 ms, then twice as long
each time, urgent and bulk alike (also on `main`). What is left under one bulk
connection is mostly on the host: up to about 90 datagrams (some 0.8 ms) wait in
the `dgram` link.

**Built** (`kernel/txq.lxl`, `net.lxl`). A socket that finds no room is noted and
served when there is room, urgent ones first, the others each in turn. While
urgent data was sent in the last second, the rest may have only a quarter of the
card's ring. Urgent means the class the kernel gave the socket from the route
(`LatencySla`), not anything a tenant sets.

**Sealed connections** are served in the same way, with a ring of their own to
count: the one to the sealing process. A socket that finds it full is noted and
served when slots come back, urgent ones first, and bulk may have a quarter of
it while there is urgent data. The sealing process still takes what it is given
in order: opened and sealed frames of both classes share its two rings.

**A slot for a SYN.** Serving waiting sockets at once keeps a ring full, and a
SYN or SYN-ACK then found no room every time it was sent again: with eight
connections both ways, the next connect was refused after 280 ms. Data and
acknowledgements leave one slot of each ring for a SYN.

**The stalls of one to two seconds** that depended on where the threads landed
had one cause. The urgent thread was woken and dispatched, but not run: on core 0
the card's next interrupt, or the wake-up interrupt of a core that writes through
core 0, was already pending at each return to it, so it got no instruction,
hundreds of times in a row. A thread that has had less than 10 us since it was
resumed now keeps the core for 30 us, with the card's interrupts off and the
inbound ring left for the timer. It needs the TSC-deadline timer. Ordinary system
calls, pipes and scheduling are unchanged with and without a card.
`tests/test_lexnet_irq_turn.py` sends datagrams without pause to a socket of core
0: a thread counting there keeps 7 to 11 % of its speed, and 0.3 % or less with
the turn taken out.

### Numbers (QEMU)

From `benchmarks/urgent_latency.py`, which says what is run: two QEMU/KVM guests
of 2 vCPUs on one machine, a `dgram` link, vCPUs pinned, three rounds with the
kernels taking turns; medians. The round trip is 1 byte each way to a
`LatencySla` service through a VIP, while another service on the same node sends.
"Before" is `d7bbbd00` with the transmit-ring and acknowledgement fixes below;
"after" is the branch with everything here. Bulk is both directions added.
These say how the two kernels differ on this set-up, not what hardware would do.

**Clear** (before / after)

| Bulk | p50, urgent off core 0 | p99, off core 0 | p50, on core 0 | p99, on core 0 | Bulk Mbit/s, off | Bulk Mbit/s, on |
|---|---|---|---|---|---|---|
| none | 86 us / 85 us | 99 us / 104 us | 68 us / 56 us | 85 us / 73 us |  |  |
| 1, one way, `BatchBg` | 682 us / 480 us | 11 ms / 770 us | 12 ms / 437 us | 72 ms / 662 us | 1,429 / 1,383 | 1,403 / 1,367 |
| 8, one way, `BatchBg` | 1.7 ms / 961 us | 132 ms / 1.2 ms | 704 ms / 969 us | 2.0 s / 1.5 ms | 1,443 / 1,416 | 1,409 / 1,371 |
| 1, both ways, `BatchBg` | 1.4 ms / 1.3 ms | 41 ms / 1.7 ms | 13 ms / 1.3 ms | 56 ms / 1.7 ms | 833 / 842 | 839 / 834 |
| 8, both ways, `BatchBg` | 43 ms / 1.6 ms | 281 ms / 2.9 ms | 3.7 ms / 1.6 ms | 88 ms / 2.8 ms | 1,933 / 2,384 | 1,983 / 2,366 |
| 1, one way, normal | 367 us / 446 us | 696 us / 733 us | 15 ms / 440 us | 45 ms / 700 us | 1,209 / 1,403 | 1,404 / 1,359 |
| 8, one way, normal | 812 us / 951 us | 41 ms / 1.2 ms | 114 ms / 952 us | 2.0 s / 2.0 ms | 1,395 / 1,426 | 1,399 / 1,420 |
| 1, both ways, normal | 496 us / 1.2 ms | 879 us / 1.5 ms | 856 us / 1.3 ms | 32 ms / 1.7 ms | 1,207 / 961 | 1,327 / 854 |
| 8, both ways, normal | 41 ms / 1.6 ms | 241 ms / 2.9 ms | 58 ms / 1.6 ms | 1.1 s / 3.4 ms | 1,778 / 2,398 | 1,426 / 2,405 |

**Sealed** (before / after)

| Bulk | p50, urgent off core 0 | p99, off core 0 | p50, on core 0 | p99, on core 0 | Bulk Mbit/s, off | Bulk Mbit/s, on |
|---|---|---|---|---|---|---|
| none | 99 us / 97 us | 138 us / 121 us | 117 us / 120 us | 149 us / 147 us |  |  |
| 1, one way, `BatchBg` | 16 ms / 322 us | 64 ms / 537 us | 422 us / 376 us | 695 us / 533 us | 1,724 / 1,657 | 1,678 / 1,655 |
| 8, one way, `BatchBg` | 61 ms / 1.1 ms | 147 ms / 1.6 ms | 41 ms / 1.1 ms | 81 ms / 1.6 ms | 1,867 / 1,875 | 1,801 / 1,863 |
| 1, both ways, `BatchBg` | 4.2 ms / 590 us | 22 ms / 945 us | 843 us / 662 us | 2.4 ms / 1.0 ms | 1,850 / 1,887 | 1,851 / 1,880 |
| 8, both ways, `BatchBg` | 13 ms / 1.8 ms | 68 ms / 3.1 ms | 42 ms / 2.5 ms | 84 ms / 3.3 ms | 2,082 / 2,210 | 2,089 / 2,190 |
| 1, one way, normal | 16 ms / 328 us | 96 ms / 532 us | 481 us / 365 us | 641 us / 542 us | 1,707 / 1,645 | 1,099 / 1,533 |
| 8, one way, normal | 2.7 s / 1.1 ms | 2.7 s / 2.5 ms | 877 us / 1.1 ms | 41 ms / 2.3 ms | 1,849 / 1,933 | 1,851 / 1,909 |
| 1, both ways, normal | 1.4 ms / 584 us | 90 ms / 1.2 ms | 724 us / 639 us | 1.3 ms / 1.1 ms | 1,681 / 1,818 | 1,428 / 1,811 |
| 8, both ways, normal | 49 ms / 1.4 ms | 150 ms / 31 ms | 42 ms / 1.5 ms | 161 ms / 15 ms | 1,862 / 2,097 | 1,825 / 2,082 |

What it costs:

- With normal bulk one way and the urgent thread off core 0, the median is higher
  than before (clear: 367 to 446 us with one connection, 812 to 951 us with
  eight) though the p99 is not.
- Sealed, eight normal connections both ways still have a p99 of 15 to 31 ms.
- One normal connection both ways moves less in total, and where both directions
  now run, the urgent round trip beside them can be slower: below.

### Both directions at once

Before, one of the two directions of a normal connection had nearly all of the
link: the thread that served the other got no instructions on the card's core
(the livelock above). The total was one stream's. Now both move, at about 460
Mbit/s each, and the sum is less than the one stream had. `--quiet` sends nothing
urgent. Clear, 2 vCPUs, 5 rounds, Mbit/s up + down:

| One connection | urgent thread | before | after |
|---|---|---|---|
| both ways, normal, nothing urgent | off core 0 | 41 + 1,209 | 463 + 466 |
| both ways, normal, nothing urgent | on core 0 | 1,056 + 274 | 438 + 436 |
| both ways, normal, urgent beside | off core 0 | 39 + 1,181 | 449 + 450 |
| both ways, normal, urgent beside | on core 0 | 1,254 + 109 | 439 + 437 |
| both ways, `BatchBg`, nothing urgent | off core 0 | 424 + 423 | 420 + 419 |
| both ways, `BatchBg`, nothing urgent | on core 0 | 416 + 415 | 414 + 413 |
| one way, normal, nothing urgent | off core 0 | 1,237 | 1,439 |
| one way, normal, nothing urgent | on core 0 | 1,432 | 1,424 |

`BatchBg` threads did not starve before, and their figures are unchanged: two
directions that both run give about 830 to 930 Mbit/s on this set-up, before and
after.

The cause is the 30 us turn alone, shown with one mechanism off at a time in
throwaway kernels. Without the quarter limit, without the slot for a SYN, or
without serving waiting sockets, the split stays at about 450 + 450. With no turn
it is 60 + 1,165 as before (urgent beside it, off core 0: 62 + 1,140, p99 0.95 ms
against 1.47 with the turn; before, 0.87). On core 0 a kernel with no turn has
urgent p99 of 32 ms and medians up to 1.4 s, so the turn stays. A limit that
restored the old total would have to starve a thread again.

### Eight connections both ways on 1 and 4 vCPUs

Clear, 3 rounds, urgent thread off core 0 (1 vCPU: there is only core 0). Bulk
Mbit/s up + down; urgent p99 where there is urgent traffic.

| vCPUs, class | bulk before | bulk after | p99 before | p99 after | nothing urgent, before | after |
|---|---|---|---|---|---|---|
| 1, `BatchBg` | 304 + 974 | 1,213 + 1,206 | 2.1 ms | 2.7 ms | 203 + 1,138 | 1,201 + 1,288 |
| 1, normal | 320 + 990 | 1,215 + 1,208 | 40 ms | 2.8 ms | 362 + 979 | 1,197 + 1,282 |
| 4, `BatchBg` | 1,118 + 805 | 1,097 + 1,093 | 362 ms | 5.9 ms | 1,090 + 804 | 1,102 + 1,121 |
| 4, normal | 1,018 + 815 | 1,121 + 1,160 | 241 ms | 4.8 ms | 1,005 + 830 | 1,177 + 1,190 |

On 1 vCPU the urgent median with `BatchBg` bulk goes from 0.45 to 1.5 ms: twice
the bulk now moves, one direction having been starved there too (without the
turn: 0.45 ms and 342 + 915).

**The second TX queue is not used.** Measured on multiqueue taps in a user
namespace. All LexWire traffic between two nodes is one UDP port pair, and the
host delivers it to the receive queue the pair was last sent from. Urgent frames
on queue 2 moved the whole pair to and fro, frames of one connection overtook
each other, and bulk fell from 1.9 Gbit/s to 13-31 Mbit/s. A source port of its
own for urgent frames restored the bulk and gave no steady gain.

**Blocking calls from another core** than the socket's: `write` and the sends
returned `EAGAIN` on a full socket. They wait now, and a signal, a close or the
task's exit ends the wait (`test_socket_migration.py`, tests 4 and 5).

**`SO_SNDTIMEO` and `SO_RCVTIMEO`** limit every blocking socket call, from the
socket's core or another: `EAGAIN` when the time is up, `EINPROGRESS` for
`connect`; an accepted connection has its listener's times
(`test_lexnet_socket_waits.py`).

**A `connect` that nothing answers** ends in `ETIMEDOUT`: the SYN is sent again
at doubling intervals for some 20 s to a node that does not seal (some 3.6 s to
one that does). `ECONNREFUSED` is for a reset. LexPlex, LexCas and the ledger
actor give a node that is down 500 ms (`SO_SNDTIMEO`). A `connect` that moves to
core 0 takes the socket's options with it: `TCP_NODELAY`, `SO_SNDBUF`,
`SO_RCVBUF`, `SO_REUSEPORT`, `SO_SNDTIMEO`, `SO_RCVTIMEO`, `IPV6_V6ONLY`,
`IPV6_UNICAST_HOPS`, `IPV6_TCLASS`, and the namespace and service of its owner.

**A send that ends in `EPIPE`** raises `SIGPIPE` unless `MSG_NOSIGNAL` is given,
from any core (the same test).

**A request from another core** that reads or writes a task's memory holds it
(`callerCopyCr3` in the serving core's peer table); an address space is freed
only when no core holds it. The serving core needs no fence, and looks at the
caller's task only if the caller's core has taken one away since the request
was sent (`takenSeq`; a request that waits keeps the value). Taking away a task that has sent such a request makes
every other core serialise (an IPI each, answered through the shootdown path),
so its exit is that much slower; other tasks exit as before. A request of a
task that has been torn down is dropped. A receive on a TCP or UDP socket that
has nothing for it touches nothing and is not held: it is held when something
has come.

**Copy-on-write after a fork.** Only the core that owns an address space can
give it a page of its own. A thread on another core, and a core answering for
one, ask the owner before writing: at the start of a system call, and again
while a `poll`, `select`, `epoll_wait` or blocking socket call waits, without
restarting its time limit. The core that answers looks only at what it is
about to write (what there is to receive), and a waiting call is looked at only
after a fork or `MADV_DONTNEED` somewhere since the last look, so that a caller
cannot hold that core with large buffers. Not covered: a fork in the
microseconds in which the answer to an already sent file or descriptor request
is on its way.

**A descriptor closed or given to another socket** while a call waits on it: the
call ends in `EBADF`, from any core (the same test; Linux would go on waiting on
the old socket).

**Seen on the way, not changed.** Reading the TSC in the kernel is `rdmsr`, which
traps under KVM (about 0.9 us a call). On a machine without a disk the "no block
request in flight" tests are false, so every card interrupt from user code takes
the long way.

**A child forked by a thread of another core than the process's.** `waitpid`
for it, from that thread, answers `ECHILD`: in a process whose first thread is on
core 0, a thread on core 1 runs `p = fork()` (the child calls `_exit(7)`) and
then `waitpid(p, &st, 0)`, which gives -1, `ECHILD`. The first thread's
`waitpid(p, &st, WNOHANG)` afterwards reaps it, status 7. From the same thread,
`pread` of a memfd that the first thread made gives `EBADF` (`read` works). Both
also at 4ce0ec6c.

**Three fixes found on the way, all also on `main`:**

- With the transmit ring full, the driver waited for a free slot without end and
  without receiving. Two nodes that both send stopped for good (reproduced with
  2 and with 4 vCPUs, eight connections both ways: core 0 of both in that wait).
  The wait is now bounded and the frame dropped.
- A delayed acknowledgement wrote its tick over the socket's generation, so a
  `shutdown` or `setsockopt` from another core was dropped without a word.
- With a multiqueue card, the second receive queue interrupted core 1, which
  does not serve the card: what arrived on it waited until core 0 woke for
  something else (41 ms round trips on a multiqueue tap, once the queue 2
  experiment made the host use it). It now interrupts core 0.


## 9. Service recovery in LexPlex (agreed 2026-12-25)

**What is wrong today.** `/deploy` commits the service to Raft and then starts it
with one HTTP call to its node. Raft holds the route, the rules and a summary, but
not what is needed to start the service again. So:

- after a node restarts, its services stay down until someone deploys them again,
  while every node goes on sending to them;
- if the leader stops between the commit and the call, the service never starts;
- nobody waits for a service's process. One that has crashed stays a zombie, and
  its replica goes on getting its share of new connections.

**What should run is in Raft.** A deploy also commits `spawn/<service>:<role>` in
`CAT_META`: the node, the whole `SpawnReq`, and an id that no other deploy has. One
service manager per node starts what is assigned to the node and does not run. It
begins when the node has caught up (`waitMayServe`) and its network rules are in
place, and looks again when the catalog changes.

- `/local/spawn` and the manager go through one lock. A spawn whose id already runs
  answers as if it had started it, so that a deploy and the manager never start the
  same thing twice, and a new deploy of the same manifest still restarts it.
- The image comes from the node's own LexCAS, else from any live node: the one that
  the deploy came from may be gone. LexCAS garbage collection keeps every manifest
  that a `spawn/` entry names.
- **Not restarted: a service with a lease** (`partitionPolicy` 1). Its standby may
  have been promoted, and two primaries would write. Promotion removes the old
  primary's entry in the same proposal. A standby is restarted as a standby.
- `/containers/stop` stops the manager until the next deploy to that node or the
  next start of LexPlex.
- With services that come back, there must be a way to be rid of one:
  `lexctl remove <service>` stops it and deletes its rows. A team can remove only
  its own.

**A process that ends** is waited for within 100 ms. Exit status 0 means that it is
finished: it is not started again. Any other end is a crash: it is started again
after 100 ms, doubling to 30 s, and from 100 ms again once it has run for 60 s. Its
log is kept, with a line that says how it ended.

**No traffic to a replica that is down.** The node that runs it tells the leader,
which commits `svcdown/<service>` (generation and a bit per replica). Every node
leaves those replicas out of the VIP table. When all are down the table keeps them,
so that a client is refused at once by the node instead of finding no route. A
replica counts as up again when its port listens, or 5 s after it started if it
never does (UDP services). A new generation starts with all replicas up. Gossip was
considered: its packet has a fixed size that older nodes insist on.

**Connections that a rule change forbids are closed.** After the VIP table, the
policy rows or the external rules change, each core goes through its established TCP
sockets in steps (at most 64 sockets per tick, only after a change) and asks the
same function as `connect` again: for a service's outgoing connections `decide`, for
incoming ones the policy row or `ingress_from`. What is no longer allowed gets RST
and `ECONNRESET`. A connection whose replica merely left the table, or whose service
has a new address or generation, is not forbidden and is left alone. System sockets
are never closed.

**Unsolicited UDP.** A service without egress rules takes a datagram from outside
the cluster only from an address and port that it has sent to in the last 180 s, or
that its socket is connected to. The nodes' own sockets are not affected. Services
with rules keep their rule, and get this one as well.

**As built.**

- The desired state, the manager and `lexctl remove` are in `user/lexplex_services.lxl`.
  `/containers/stop` and `/shutdown` hold what they stop until that service is deployed
  again, not until the next deploy to the node: an unrelated deploy started the stopped
  services again (gate 62b).
- A removed service's slot and service id are kept aside (`retired_slot/`, `retired_svc/`):
  the same name gets its own back, and another gets one only when no unused number is left,
  the longest retired first. Kernels that have not yet heard of the removal therefore
  cannot mistake a new service for the old one.
- A service that exited with 0 is started again when its node restarts: it is still
  deployed. An instance started by `/local/spawn` alone is waited for but not restarted.
- Draining a node takes its routes out of every node's VIP table and stops deploys to it
  (the row `drain/<node>` in `CAT_META`; `lexctl admin undrain` deletes it). The manager does
  not look at it: what runs there keeps running and is restarted.
- A failover goes onto a drained node all the same, and the route it makes stays: the route
  row and `/vip/sync` carry `failover`, a promoted lease says the same for an older leader's,
  and it is matched by the route's generation. Gate 49B drains the standby's node before it
  kills the primary.
- `/rollback` repeats the deploy that the spawn entry holds, with the previous manifest and
  the next generation; who may reach the service stays as it now is. The operator rolling
  back a team's service deploys as that team, under its limits. A service with a lease or a
  standby is refused (409 `NO_ROLLBACK_WITH_A_STANDBY`): one deploy cannot make two roles,
  and after a promotion they have changed places. A service without an entry is rolled back
  from its summary row as before, which knows no arguments and takes `vipPort + 10000` as
  the target port.
- **A failover is in Raft** (2026-12-25). One proposal deletes the old primary's entry,
  moves the route and the placement, marks the standby's entry (`promoted`: the new
  generation and the port of `/promote`) and rewrites the `lease/` row (the new primary,
  the generation, `promoted`). A node that reads the row never fails over on its account.
  The service manager starts a marked standby and sends it the failover's `POST /promote`
  until it answers `PROMOTE_OK`; until then the replica is down.
  - The standby is promoted first and the proposal follows (`POST /svc/promoted` from the
    node that did it to the leader, again until it is there): the failover takes no
    longer. The leader writes it between deploys and removals, and only if the lease row
    and both entries are still those that the failover was decided on. If only the primary
    has been deployed again, the standby that was just promoted gets a new spawn id and
    starts afresh as a standby.
  - Deploying the primary again after a failover does the same to the standby's entry, so
    that there are not two primaries, and the deploy's generation is raised above the
    failover's: routes ignore an older one.
  - A leader does not promote a standby whose entry is on another node than the lease's.
  - If the node that promoted dies before its report arrives, nothing records the
    failover: nodes that restart route to the old primary's node, and there is no primary
    there. A restart of the standby's node makes the leader promote it again, and records
    it. There are never two primaries.
- A node's port is one team's (the operator's services count as a team). A deploy that
  would take another team's replica port, standby replication port or ingress port, or
  whose ingress port is such a port, gets 409 `PORT_TAKEN`, without the other's name. The
  leader looks before anything is written and again as it writes, one deploy at a time and
  only when all in its log is applied, so of two deploys for one port the later is refused
  and never enters the log. A node refuses a spawn that would stop another team's instance.
  An entry of another team is never deleted by a deploy. In the kernel a plain SYN to an
  ingress port reaches only a listener of the system, whatever a service has bound there.
- Connections are looked over by `kernel/netrecheck.lxl`. The node's own connections are
  never closed, but a client from outside on an ingress port that `ingress_from` no longer
  allows is, although a socket of the node accepted it.
- The UDP rule takes a page for each service socket that sends outside: 170 destinations,
  the longest unused dropped. Simulator cases `policy-recheck` and `udp-solicited`, and
  `tests/test_lexnet_recheck.py` on a live kernel.
- Daemon memory (2026-12-25): nothing grows with use. RSS is 16.7 MB after start and
  17.0-17.2 MB after the first deploys, then flat through 20 deploys, 12 MB images and
  status polling; before this work it was the same less 40 KB. About 5.3 MB is code and
  libraries. The heap comes in 2 MiB chunks that LexKernel backs with huge pages at first
  touch (it ignores `MADV_NOHUGEPAGE`), so RSS moves in steps of 2 MiB as the allocator
  takes a chunk or its idle trim retires one. Gate 47's limit, then 17000 KiB (18000 since
  2026-12-28), was within one
  such step: on the developer cluster the daemon passes it after a few deploys, with or
  without this work.

## 10. The same priority classes for CPU, disk and network (agreed 2026-12-25)

The classes are those of the scheduler: critical system, urgent (`LatencySla`),
interactive, background, with CPU weights 16384, 4096, 1024 and 128. In this order,
each step measured against the one before:

1. **Class ceiling and a safer default.** A running program may lower its class but
   not raise it above the one it was deployed with. To be reproduced first:
   `setpriority`, `ioprio_set`, `SYS_LEXELL_SET_ENCLAVE`, a native-ring request that
   claims `LATENCY_SLA`, and uid 0 inside a tenant. A service that names no class is
   interactive; today it gets the highest that its team's grant allows. For the user
   docs: such services drop to interactive at their next deploy.
2. **Network.** Four weighted classes for all traffic; a share that is not used goes
   to whoever needs it. The class is the destination service's, but a background
   sender stays background. Above the classes, a share for each team.
3. **Timed pacing.** Optional link speed for a node and cap for a service, by time of
   departure, on the TSC-deadline timer and before sealing. Without either setting
   nothing is paced and nothing is slower.
4. **Disk.** The same weighted shares in place of today's single limit (background
   may not start above 24 of 32 slots).
5. **CPU shares for each team.** In the scheduler, on its own, with speed checks
   before and after.
6. **One test** that loads CPU, disk and network together, with a hostile tenant
   (everything urgent, many threads and connections) beside a well-behaved one.

**Tenant protections**, since classes alone protect nobody when everyone claims to be
urgent:

- Fair share for each team first, then by class within the team. Equal unless the
  grant gives a weight. More threads, connections or replicas earn nothing more. The
  system has a reserved share. On each machine, not across the cluster.
- An urgent allowance for each team (`slaDiskSlotBudgetPct` is in the grant today but
  nothing enforces it). Urgent work beyond it counts as interactive.
- The class ceiling and the default of step 1.

The default share and allowance are set after measuring, not before.

**Step 1 as built.**

- The ceiling is two bits of the enclave tag's flags (4 and 5), not a field of the Tcb: fork,
  clone, exec, migration and every message carry it already. `SET_SERVICE_CTX` sets it from the
  class the task has; `wlm.clampClass` is the one rule. A program cannot name the bits.
- Only `CAP_WLM_ADMIN` goes above a ceiling. Uid 0 does not.
- Urgent data raises a task of no service only. A service's task has its class already, or a
  lower one that it chose, so there is nothing to undo.
- No program can be given class 0 (`SET_ENCLAVE(0)` answers `-EPERM`, or `-EINVAL` with the
  privilege), so a service deployed `critical` runs at 1, as before (it inherited the daemon's).
- A tenant had a way to uid 0: a user of 65536 or more made `SET_SERVICE_CTX` fail, and the
  program ran without one. The child now ends there, and the deploy says `UID_OUT_OF_RANGE`.
- A client of an urgent service still sends its own frames as urgent (the route's class): step 2.

**Step 2, design (network).** `kernel/txq.lxl` today knows two kinds of waiting socket,
urgent and other, and takes them in turn, so a team with a hundred connections gets a
hundred turns. In its place:

- *A flow is a team and a class*, for each of the two rings (the card's or the bridge's, and
  the one to the sealing process). The team is the one that sends; it is fixed when the
  socket connects, is accepted or first sends, like the class. The system (no service, or
  an operator's service: team 0) is a team with a reserved weight.
- *The class of a connection* is that of the destination service's route; without a route it
  is the sender's own. A sender whose class is background stays background. What a server
  answers has the server's class.
- *Order when there is no room.* Among teams: the one that has sent least for its weight
  (a virtual time each, in bytes over weight). Within the team: the same among its
  classes, with the scheduler's weights 16384, 4096, 1024 and 128. A flow that comes back
  after silence starts at the present virtual time: silence earns nothing. Within a flow
  the sockets take turns.
- *Urgent first, within an allowance.* A team's urgent data goes before other teams' data as
  long as its urgent bytes are within its allowance, a part of what the ring has carried
  lately plus a small burst. Beyond it the data counts as interactive, in the team's own
  share. The part of the ring that other data may fill while there is urgent data stays.
- *With room and nobody waiting* a segment is sent at once and only counted: one lookup and
  two additions. Nothing is held back for a class or team that is silent.
- *Datagrams* are counted in the same way. While others wait, a datagram of a flow that is
  ahead of its share finds no room, which is what its sender sees today on a full ring.
- *Weight and allowance* come from the grant (`share`, `urgent_pct`, both optional and part
  of what is signed only when given, so that stored grants stay valid) and reach the kernel
  with the VIP table's publication.
- The share is of what this node sends. Nothing here limits what other nodes send to it.

**Step 2 as built.**

- *Queues, not bitmaps* (`kernel/txq.lxl`): one `next` per socket, so a socket waits in one
  queue at most, and a table of 64 teams (slot 0 is the system's), each with a queue, a
  virtual time and a byte count for every ring and class. With the table full, a team silent
  for a second or longer gives up its slot; if none is, the newcomer shares the slot its
  number points at, and is counted and served as that team. Closing a socket takes it out of
  its queue before the slot can be used again. The state is 128 KiB, allocated when there are
  sockets and a card, and kept while grants have been published.
- *The tag* (team, and the class of who sends) is in the socket's `SockLw` entry, which the
  send path reads anyway. It is set when the socket is made (not at the first send), and
  again at bind, connect and accept. An accepted socket takes the class of the task that
  accepts, not what a packet claims.
- *Picking.* Among teams within their allowance the one with the least virtual time sends its
  urgent data. Otherwise the team with the least virtual time sends, from the class of its
  own with the least. A turn is 64 KiB: with 16 KiB, the round trip p99 beside 8 connections
  both ways was about 40 % worse than with the old full drain. A socket with other than urgent data now also waits
  if urgent data waits.
- *Allowance.* Urgent bytes against what the ring has carried lately (halved every 64 ms),
  plus 64 KiB. Only urgent data within it keeps other data to a quarter of the ring. The
  system has no limit on its urgent data.
- *What is counted*: TCP segments, segmented (TSO) and zero-copy sends, retransmissions,
  ACKs, SYNs, FINs, UDP and raw datagrams, with their headers. Retransmissions, ACKs, SYNs
  and FINs are never held back. ARP, NDP, resets, SYN cookies, stale-route notices and echo
  replies are not counted. Loopback does not go to the card.
- *Counting is done in batches* (`owe` and `settle`). The bytes of a team and class add up
  while the same one keeps sending; the share arithmetic is done when another sends, after
  64 KiB, and before a choice or an allowance that they could change. The frame that
  admission has just let go is counted under the tag admission looked up.
- *Sealed and clear traffic.* The sealing process's output into the card's ring is not
  weighed against clear traffic there, so shares hold among sealed and among clear traffic
  but not between the two.
- *Datagrams.* One is refused (`EIO`, as with a full ring) while another team waits, or had
  one refused within 8 ms, and is behind, or while the team's own other class waits and is
  behind.
- *Grants.* `share` is in the signed text only when given. LexPlex gives the kernel the teams
  whose grants say other than the defaults (`SET_VIP_TABLE`, operation 7), on every node,
  when the catalog changes. The kernel takes weights 1..10000 and allowances 0..100.
- *A live upgrade* from a kernel with the four bitmaps finds another layout and replaces the
  state: what was held is sent again by the persist timer, and sockets opened before count as
  the system's, interactive, until they connect again.

**Step 2, measured (QEMU numbers, not the speed of any hardware).**
`benchmarks/team_shares.py`: node 2 sends to node 1. A hostile team (32 `latency-sla`
threads on 32 connections to an urgent service, 4 threads flooding datagrams) runs beside
team 1 or the system. 4 vCPUs, three rounds, medians; before is `9dbbdc5f`.

| beside the hostile team | before | after |
|---|---|---|
| team 1, 8 connections: its part of the bytes | 6 % | 50 % |
| the same, urgent | 20 % | 47 % |
| team 1, 1 connection: its part | 6 % | 26 % |
| the same, urgent | 3 % | 34 % |
| system, 8 connections: its part (weights say 80 %) | 6 % | 75 % |
| urgent round trip p50 / p99, ms | 6.3 / 46 | 1.2 / 3.4 |
| interactive round trip p50 / p99, ms | 1.17 / 2.7 | 1.19 / 3.2 |
| system's interactive round trip p50 / p99, ms | 1.44 / 3.1 | **1.79 / 3.5** |

One connection sends no more than its window in a round trip, so its part stays small
whatever the queue does. The system gets less than its weight says because the team's
urgent allowance goes first.

The system's round trips are slower for one reason: the datagrams. Before, a full ring
refused them (8 Mbit/s got through); now they get the hostile team's share (290 Mbit/s),
and the link and the receiver carry that much more. With a hostile team of connections
only:

| beside 32 hostile connections, no datagrams | before | after |
|---|---|---|
| interactive round trip p50 / p99, ms | 0.86 / 2.3 | 0.97 / 1.8 |
| urgent round trip p50 / p99, ms | 5.7 / 38 | 0.96 / 1.7 |
| system's interactive round trip p50 / p99, ms | 0.91 / 2.4 | 0.97 / 1.7 |
| team 1, 8 connections: its part | 7 % | 50 % |

**The allowance.** Tried with 10, 25 and 50 (datagrams on):

| allowance | 10 | 25 | 50 |
|---|---|---|---|
| interactive round trip p50 / p99, ms | 1.02 / 2.9 | 1.15 / 3.2 | 1.61 / 3.4 |
| urgent round trip p50 / p99, ms | 1.07 / 3.2 | 1.26 / 3.3 | 1.66 / 3.5 |
| system, 8 connections: its part | 78 % | 75 % | 50 % |
| team 1, 8 urgent connections: its part | 49 % | 48 % | 50 % |

The default stays 25: 10 is hardly better, and 50 is worse for everybody else.

The first table holds with the counting in batches (below), measured again: the same parts,
urgent 1.19 / 3.4 ms, interactive 1.16 / 3.2 ms, system 1.79 / 3.6 ms. The other two tables
are from before that change and were not measured again.

**Without contention** (`benchmarks/urgent_latency.py`, two guests). The first build of this
step was slower beside bulk traffic: with eight connections sending up, urgent round trips
had a p50 about 22 us higher (968 to 988 us), with one connection 5 to 9 us. The cause was
processor time per frame on the sending node, established one change at a time:

- the new kernel on the receiving node only changed nothing (969 us), on the sending node
  only it showed all of it (986 us);
- the frames on the wire were the same in size and number, and turns without a limit gave
  the same time as 64 KiB turns;
- counting no frame gave 965 us, each frame once 979 us, each frame four times 1004 us (the
  old kernel in that run: 960 us).

The share arithmetic is now done in batches, the tag is looked up once for a frame, and the
team's slot only for urgent data. 12 rounds, clear, urgent round trip p50 in us, as before
this step / with it / before again:

| | off core 0, 1 B | off core 0, 1024 B | on core 0, 1 B | on core 0, 1024 B |
|---|---|---|---|---|
| one connection up | 488 / 493 / 488 | 494 / 498 / 492 | 440 / 444 / 441 | 445 / 448 / 444 |
| eight connections up | 968 / 978 / 968 | 968 / 977 / 969 | 971 / 980 / 970 | 973 / 981 / 970 |

**Still slower:** about 1 % here, 3 to 5 us beside one connection and 8 to 10 us beside
eight, where the old kernel against itself differs by 0 to 3 us. What is left is the queues
and a little counting. Two builds of the new kernel that do the same things differed by
5 us, so the rest was not chased further. p99 and bulk throughput in these runs do not
differ. Sealed traffic and traffic both ways were measured only before the batching: bulk
throughput -6 to +3 % with ranges that overlap, and tails too noisy to judge.

Idle round trips are unchanged. On loopback (UDP, connect, TCP) and in fork+exit, 16 rounds
with the old kernel run twice show no difference beyond the noise (within 3 % either
way).

**A finding that is older than this step.** Small round trips get longer each time a sender
of many connections starts and stops again (1.15 to 1.6 ms over eight restarts on the old
kernel, p99 3.0 to 4.8 ms; 1.6 to 2.5 ms and 4.3 to 14 ms with the new one while turns
were 16 KiB). With the sender left running they do not. The cause was not looked for.

**Step 3, design (timed pacing).** A full ring decides who goes next only when the card is
the slowest place on the way. If the switch or the provider's limit is slower, the queue
forms there, where nobody knows teams or classes. A stated link speed keeps the queue in the
kernel.

- *Two settings, both optional.* A node's link speed (node configuration) and a service's cap
  (deployment, for each instance's node: all replicas on one node share it). Both limit what
  is sent, not what is received. With neither, no clock is read, nothing is compared but one
  zero, and nothing is slower.
- *Before sealing.* The decision is made where a segment is admitted (`txAdmit`, `flushRing`,
  the datagram path), for the card's ring and the ring to the sealing process alike. What is
  counted is what goes on the wire: headers, the sealing overhead for sealed frames, and
  Ethernet's 24 bytes a frame.
- *Link: one time of departure for the node.* A frame of n bytes moves it by n over the
  speed. Data may go while it is no further ahead of now than a small burst (100 us of the
  speed, at least one frame as large as the stack makes). A link that was idle has saved
  nothing beyond the burst.
- *One order for both rings.* With a link speed the choice of who goes next is made over
  sealed and clear traffic together, each team with one virtual time. So shares hold between
  the two, which without a link speed they do not. Urgent data within its allowance still
  goes first.
- *Cap: a time of departure for each capped service.* A socket of a service that is ahead of
  its cap waits in that service's queue, not in its team's, so it holds up nobody. When its
  time comes it goes on to its team's queue like any other. A cap gives no right to a share.
- *Datagrams* ahead of the link or the cap are refused as on a full ring. Retransmissions,
  acknowledgements, SYNs and FINs are counted, never held.
- *The timer.* The next departure that somebody waits for is one more deadline of core 0's
  TSC-deadline timer, in idle and while a thread runs there, beside the interrupt turn's
  and the scheduler's; none is armed when nobody waits. Without a TSC-deadline timer the
  1 ms tick serves, with a burst of 1 ms.
- *Loopback* is not paced and does not count.

**Step 3 as built.**

- *Clocks* (`kernel/pace.lxl`): a link's and each cap's time of departure, in TSC cycles with
  16 bits of fraction. The TSC is read by the `rdtsc` instruction, a new intrinsic:
  `arch.rdtsc` reads the MSR, which traps to the hypervisor. A burst is 100 us, or 1 ms
  without a TSC-deadline timer.
- *Settings.* `link_mbit` in `lexplex.conf`; `cap_mbit` in `lex.yaml`, `capMbit` in a deploy
  request and as a member of the service's network rules in Raft. It is no field of those
  records, so a service without a cap is written and hashed as before. `SET_VIP_TABLE`
  operation 8 takes the link speed (a `u32`, count 0 for none) and operation 9 the caps
  (`slot u16, 0 u16, mbit u32`, at most 128), with the checks of the others. 0, negative
  and more than 1,000,000 are refused by `lexctl`, the API, `lexplex.conf` and the kernel.
- *The queues* (`kernel/txq.lxl`): a queue for each cap beside the teams'. With a link speed
  the two rings are one order.
- *The timer.* The earliest departure that somebody waits for shortens core 0's armed
  deadline, also while a thread runs there (`paceArm`), and counts in the idle loop's next
  wake-up. A deadline that is only the pacing's sends and resumes the thread, and takes no
  scheduler tick. With neither setting one byte of the core is tested.
- *A setting that changes* moves what waits for a cap back to its team's queue and has the
  queues looked at by the next timer. Nothing is sent from inside the system call, whose
  stack would not take it.

Where it differs from the design:

- *A cap's bytes are counted when a socket leaves the cap's queue*, not when it sends: it is
  given what 10 ms carry, at most 64 KiB, or a turn of 64 KiB when others of its team wait
  before it, and what it does not use is given back. Counted at the send, a service that
  waited for its cap and then again in its team's queue lost the time between: in the
  simulator it got 56 % of its cap beside other traffic on a paced link.
- *Datagrams are not always refused ahead of the clock.* While connections wait for a clock
  they are served the moment it frees, and a datagram never found it free. Their turns now
  let datagrams send as many bytes, up to 2 ms ahead. The link never refuses the system's
  datagrams, nor urgent ones within their allowance, and one it refuses is waited for as on
  a full ring: before this, a team flooding datagrams cost the system a fifth of its own in
  the simulator.
- *A second departure counts data alone*, at four times its time, and data goes when either
  allows: acknowledgements and retransmissions, which are never held, cannot take more
  than three quarters of a speed.

Not counted: ARP, ping answers and the frames of LexWire's handshake, which are no socket's;
loopback. What `lexplex` relays from an ingress port is not under the service's cap.
`SockExt`'s unused pacing fields are now `spare`: nothing read them, and the record's
layout is carried over a live upgrade. Older nodes ignore `capMbit` and `link_mbit`; an
older leader drops a cap from a deploy; an older kernel refuses the two operations, which
`lexplex` logs.

**Step 3, tests.** The simulator has a TSC of its own and pacing timers (`rdtsc` traps in
its process). Ten cases: rates at 1 to 1000 Mbit/s within 2 %, shares by team and class,
sealed beside clear, caps with a neighbour, idle links, changed and removed settings, sockets
closed while they wait, datagrams, the clock arithmetic up to 100 Gbit/s, and the random
cases with pacing on. `tests/test_lexnet_policy.py` checks the two operations' refusals
and gate 64 that the settings reach every node, also one that restarts, and that a cap
holds (20 Mbit/s: 18.2 of data, 363.6 without it).

**After a live upgrade or a rollback** LexPlex gives the kernel the link speed, the caps and
the teams' shares again: a kernel that lays the queues' state out otherwise drops what the one
before it left, the shares of step 2 too, and one without pacing has refused the link speed.
`applyKernelLocal` gives them right after each swap (`kernelChanged`), and counts it, so that
the task that publishes the external addresses gives them once more: a list that changed
meanwhile is then given last. What waited in the dropped queues goes on by its ACKs or
persist timer. Gate 64 changes kernels under capped and uncapped transfers: to other queues,
back from one that trips the rollback, and to the same ones. Without this, after the first of
these a cap of 20 Mbit/s gave 909, a link of 100 gave 914, and shares of 3 to 1 gave 1 to 1.

**Step 3, measured (QEMU numbers, not the speed of any hardware).** `team_shares.py` as in
step 2, 4 vCPUs, three rounds, medians.

With a link speed of 500 Mbit/s on both nodes. Round trips are p50 / p99 in us; "8 conns"
is the part of the bytes that team 1's, or the system's, eight connections got.

| | clear | sealed | hostile team sealed, system clear |
|---|---|---|---|
| team 1 alone, one connection, Mbit/s of data | 465 | 455 | |
| interactive round trip beside the hostile team | 194 / 292 | 298 / 600 | |
| urgent round trip beside it | 216 / 318 | 298 / 655 | 299 / 623 |
| system's interactive round trip beside it | 218 / 318 | 368 / 1466 | 259 / 1578 |
| team 1, 8 conns | 49 % | 49 % | |
| system, 8 conns (weights say 80 %) | 73 % | 73 % | 73 % |

Without a link speed the same round trips are, clear: interactive 1.8 / 3.8 ms, urgent 1.3 /
3.5 ms, system 1.2 / 3.4 ms; sealed: interactive 2.8 / 4.1 ms, urgent 2.7 / 3.9 ms, system
12 to 40 ms with p99 of 280 ms. The link speed takes the queue away from where it is slow:
here the pair of guests carries about 1.1 Gbit/s clear.

With no link speed and a cap of 200 Mbit/s on the hostile team's service, that team got 196,
team 1's one connection 1096 (1101 without the cap), and its interactive round trip was 119
/ 386 us.

Core 0 takes a whole host CPU in every one of these cases, with and without a link speed,
idle ones too: the kernel polls in these guests. What pacing costs it was not measured.

**With neither setting**, against `808d06b1`, old / new / old again. `team_shares.py` sealed:
the same. `urgent_latency.py`, clear, in sixteen rounds of its `bg8up` case: p99 1.20 to
1.23 ms in all three, on core 0 and off it, p999 within old against old, p50 0.7 to 1 %
higher, and level (0.97 ms) with both kernels moved by 16 bytes a function.

Loopback, which looked 2 to 4 % slower (UDP round trip 8.9 to 9.2 us, TCP and connect about
1 %, fork+exit 1.3 %), is **where the code landed**, not what it does:

- `808d06b1` with 8 to 48 bytes before every function (`LXL_PADB`, the compiler's own switch for
  this) is itself 2.9 to 3.9 % slower in the UDP round trip than as built, and up to 5 % in
  connect. Nothing else differs.
- Both kernels at eight such placements, mean of the eight, new against old: UDP round trip
  +0.7 % across cores and +0.5 % on one, TCP +0.7 and +0.6, connect +0.1 and -0.5, fork+exit
  +0.2. The eight placements of one kernel lie 2 to 5 % apart.
- One change at a time gave nothing: the 16 bytes that `CoreLocal` grew, the service slot
  inherited by a listener's children, the tests of `paceOn` on the way to a thread.
- Aligning every function to 64 bytes (`LXL_FALIGN=64`) narrows the spread but does not end
  it, and costs fork+exit 1.3 %. Not taken.

The urgent round trip beside the hostile team read 2 to 6 % higher in runs of one binary
each, about as far as the old kernel was from itself; it was not measured over placements.

**Step 4, design (disk).** Tenants cannot open a raw disk, so all they do to the disk goes
through a file system server (`lexfsd`), which serves one request at a time. The kernel keeps
what waits for it: 32 requests in the channel and 64 behind them, first come first served, and
answers `EAGAIN` when both are full. So a team with many threads takes nearly all of the
server's time, and can have other teams' requests refused.

- *What is shared is the server's time*, measured: from when it could begin a request (handed
  over, and the one before answered) to its answer. That counts seeks, the journal and cache
  hits for what they cost, and needs no model of the device.
- *Who is next* is decided as on the network (`kernel/txq.lxl`): the team that has had least
  for its weight, within it the class that has had least, with the scheduler's weights; urgent
  requests first within the team's allowance (`share` and `urgent_pct` of the grant, the same
  values). The class is the caller's own: there is no destination service. Silence earns
  nothing. Requests of one team and class keep their order.
- *While more than one team or class waits, the channel is kept short*, as what is in it can
  no longer be put in another order. With one of them alone it is filled as today.
- *The waiting places* cannot all be one team's: some are kept for teams that hold few.
- *Written data that is not on the disk yet* is paid for by who wrote it. A sync by one team
  must not have to write, at its own cost and time, what another has piled up: a team with
  more than a set amount unwritten writes it out in its own next request.
- *The system's requests* (LexPlex's Raft log above all) are team 0's, with its weight.
- *Raw disks* (`/dev/vda`, NVMe, the native rings) are the operator's alone. Their queues are
  per core and stay as they are, with background work limited to 24 of 32 slots.
- *Nobody else waits*: the same path as today, two additions more.

**Step 4 as built** (`kernel/diskq.lxl`; where it differs from the design above, this holds).

- *Who is next* is chosen as on the network, with the grants' `share` and `urgent_pct`, weighed
  again when the grants change. The network's scheduler itself is not shared: it works on
  sockets and bytes, this on requests and time; `catchUp`, `faded` and `classCost` are.
- *The channel holds one request*, not a few, while others wait. The server asks for more in the
  call that brings its answers, and the choice is made there, so one keeps it busy. Beside 120
  hostile threads, team 1's 4 KiB read was 1.2 ms at one, 3.5 ms at two and 20 ms at four.
  Syncs waiting then go together whatever the number, as they are one write. "Others wait" means:
  two teams or classes asked within a second.
- *A team that asks seldom* is not there "within a second". Once two have used a server, one that
  is alone is given its short requests as before, but at most 512 KiB of long reads and writes
  ahead, syncs apart. Without this, a team that read 4 KiB or wrote and synced every 2 s waited
  behind 32 of another's requests, some of 2 MiB: 18 ms in the middle and 35 ms at worst for the
  read; with it, 4 and 5 ms. The first request of a team never seen before can still find 32
  there. Keeping the one-request rule on for 60 s instead gave 3 and 5 ms, but that lone team
  did 7 % fewer calls of a mixed load, and any system process would have switched it on.
- *A long read is cut in 256 KiB pieces* while others wait, and each piece takes its turn; so
  does each piece of a write longer than 2 MiB. A write is not cut further: one that appends
  must stay in one piece.
- *No program is refused for want of a waiting place.* What does not fit the 64 places waits in
  pages added for it (bounded by the number of tasks); only no memory refuses. The last 8 places
  are for a team that has none, and a freed place goes to the team that holds fewest.
- *Lock requests do not take turns* (flock, fcntl, the close and exit that release). They keep
  one order among all teams: a close is sent without anybody waiting, and a lock asked for after
  it must not get there first. Made to wait for turns in that order, one team's backlog of them
  held everybody's: beside 120 hostile threads, 30 of them using flock, an fcntl lock and unlock
  took 170 ms and an open and close of a locked file 86 ms (6 and 4 us alone). The server
  answers them from memory, so they are given to it as they come, at most 28 at once, ahead of
  queued reads and writes, and charged to their teams like the rest. They do not stay in the
  added pages behind reads either. A request waiting for a lock is retried at once, as before.
- *Time* is what `lexfsd` says each request took (ABI version 5: by slot, in the unused part of
  the channel's first page). A server that says nothing, such as one still running under a
  kernel swapped live, is charged by sizes. Syncs answered together are one write: its time is
  divided by what each team had written since it was last all on the device.
- *Unwritten data:* a team with more than 2 MiB written and not on the device has its next
  write write it out, while two teams use the server. So another's sync does at most about 2 MiB
  a team that is not its own.
- *Live swap:* `LexFsReq` and all that was before in the channel's state are where they were; the
  new state is at its end, where an old kernel left zeroes. The shared page only gained fields
  in unused space, so an old server keeps working, and the kernel believes times only from a
  server that says 5. A swap back to an older kernel while requests wait in the added pages
  would lose them.
- *Cost where nobody else asks.* Step 4 as first built made a team that is alone 2 to 7 %
  slower. That is paid back by dropping work the request path did before step 4 too: a request
  is copied from the queue once, into its slot, without an empty one being filled first; of a
  path only the bytes in use are copied or cleared; and a call on an open file or a path reads
  the few fields it needs of the mount entry and copies none. Against the kernel before step 4
  (QEMU/KVM, virtual-only, 2 vCPUs, one team, everything cached, medians of 14, us a call; for
  the reads over all threads):

  | | before | step 4 | now | before, after a 2nd team | step 4 | now |
  |---|---|---|---|---|---|---|
  | 4 KiB write | 2.58 | 2.67 | 2.42 | 2.56 | 2.75 | 2.50 |
  | create + close + unlink | 6.63 | 6.84 | 6.51 | 6.65 | 6.94 | 6.64 |
  | fcntl lock + unlock | 5.86 | 6.09 | 5.63 | 5.87 | 6.20 | 5.77 |
  | open + close | 3.97 | 4.04 | 3.82 | 3.98 | 4.11 | 3.88 |
  | 4 KiB read, 8 threads | 1.60 | 1.59 | 1.54 | 1.60 | 1.60 | 1.62 |
  | 60 threads | 2.32 | 2.33 | 2.27 | 2.31 | 2.29 | 2.24 |
  | 120 threads | 3.13 | 3.16 | 3.09 | 3.13 | 3.15 | 3.09 |

  `disk_shares.py --only lone_read --cache-mb 128` on 4 vCPUs, calls a second before step 4
  and now: 428,000 and 432,000 with 8 threads, 602,000 and 639,000 with 60, 545,000 and
  546,000 with 120. Not taken, as nothing was left to gain or too little: putting a request
  straight into a slot when nothing waits; reading no counter in `lexfsd` while nobody else
  asks (25 ns of a create + close + unlink, and it needs the server to say that it knows the
  wish); a spare page for the overflow. `ticksNow()` is not used in any of this: it is RDMSR,
  which KVM traps, and cost 1 us a request.
- *Found on the way, not changed:* a core that runs a program is sent an interrupt for each
  message of another core (`ring.tryPush`, urgent). How often that happens depends on how
  long the server's core spends in the kernel, so a faster path can lose by it at one number
  of threads and win at the next: before these changes 4 threads were 10 % slower than before
  step 4, with only the first of them 8 threads were 20 % slower and 16 were 17 % faster. With
  that interrupt switched off (not a fix: a program is then not reached until it enters the
  kernel) cached reads of 8 to 16 threads are 12 to 38 % faster, before step 4 and now. Beside
  the hostile team it shows too: `open_busy` 302 calls a second against 325 before these
  changes and `busy_fsync` 235 against 243 (6 rounds); with the interrupt off the two kernels
  are equal there.
- *Not done:* the server's own CPU is not bounded by any of this (step 5), an urgent team's
  requests are ordered but its program still competes for the CPU as before, and a resource
  manager's mounts are served in arrival order.

Measured with `benchmarks/disk_shares.py` (QEMU numbers, virtual only: 4 vCPUs, the disk's
image in memory throttled to 20,000 IOPS and 400 MB/s, lexfsd's cache 4 MiB, shares 1:1, team
2 with 120 threads; medians of 3 runs, time in us; "before" is without step 4; for the calls made
every 2 s the p99 columns hold the slowest):

| case | p50 before | p50 after | p99 before | p99 after | calls/s before, after | refused before, after |
|---|---|---|---|---|---|---|
| read alone | 48 | 48 | 1,082 | 1,085 | 3739, 3738 | 0, 0 |
| write + fsync alone | 59 | 60 | 1,093 | 1,094 | 6859, 6858 | 0, 0 |
| 1 MiB stream alone | 2,417 | 2,430 | 5,596 | 5,606 | 394, 394 | 0, 0 |
| read beside team 2 | 423,882 | 3,450 | 839,020 | 8,371 | 2, 320 | 60,988, 0 |
| write + fsync beside | 932,349 | 3,587 | 1,089,550 | 10,960 | 1, 253 | 59,665, 0 |
| stream beside | 739,772 | 4,903 | 838,274 | 15,120 | 2, 189 | 67,950, 0 |
| read, team 1 urgent | 90,623 | 2,690 | 157,227 | 8,538 | 11, 335 | 8,298, 0 |
| write + fsync, team 1 urgent | 168,838 | 3,526 | 303,584 | 10,855 | 5, 270 | 14,105, 0 |
| read, team 2 urgent | 9.8 s | 3,526 | 9.8 s | 9,103 | 0, 281 | 21,487, 0 |
| write + fsync, team 2 urgent | 22 s | 4,895 | 22 s | 11,747 | 0, 201 | 48,721, 0 |
| stream, team 2 urgent | 13 s | 5,944 | 15 s | 16,455 | 0, 162 | 37,422, 0 |
| fsync beside unsynced writes (`--cache-mb 64`) | 232,938 | 15,616 | 923,176 | 17,073 | 3, 66 | 489, 0 |
| fcntl lock + unlock beside team 2, 30 of its threads in flock | 662,439 | 6,671 | 1,428,525 | 33,003 | 1, 113 | 88,914, 0 |
| open + close of a locked file beside the same | refused | 2,681 | refused | 20,171 | 0, 219 | 101, 0 |
| 4 KiB read every 2 s beside team 2 | 377,464 | 3,700 | 1,391,886 | 5,309 | - | - |
| write + fsync every 2 s beside team 2 | 908,063 | 6,010 | 1,593,404 | 8,024 | - | - |

Team 2 was refused about 550,000 times a second before and never after. It pays for what
team 1 now gets: beside team 1's stream it moves 181 MB/s where it moved 371. Beside team 1's
small reads the disk moves 6 to 17 % less in all, as half the server's time goes to reads that
move little; where team 2 wrote without syncing, its 4.3 GB/s into the cache became the disk's
400 MB/s.

**Step 5, design (CPU shares for each team).** Written before the code. What came out
differently is under "Step 5 as built".

*What the scheduler does today, and what of it is in the way.*

- Each core schedules its own threads: critical first, then on core 0 the daemons (`lexfsd`),
  then EEVDF by class weight and nice. There are no groups. A team with 100 threads against a
  team with one gets 100 parts to 1.
- CPU time is **sampled**: the thread that runs when the 1 ms timer fires is charged one tick
  (`eevdfAccountTick`). A thread that runs and sleeps between two ticks pays nothing. Shares
  cannot stand on that.
- Nothing knows what other cores run. Threads are placed at clone, processes at exec. Only
  threads move later (`tryPushMigrateToIdlePeer`), and only from a core with a queue to an idle
  AP core, at most once in 8 ms. An idle core takes nothing by itself.

*The rule.* Per machine, between teams with runnable threads: CPU time in proportion to the
grants' `share` (team 100 by default, system, team 0, 400). Then, within a team, the classes as
today: EEVDF with weights 16384, 4096, 1024, 128 over that team's threads alone. Threads,
processes and replicas of a team add nothing: they are one team id. A share that a team does
not use goes to whoever wants it.

*Accounting.* Real time, by `arch.tscNow()`, only while shares are on (below): stamped when a
thread is picked, charged to its team when the core leaves it (the entry of `scheduleNext`
and the two direct handoffs between `lexfsd` and a client, which do not go through it).
System calls of the thread are inside that and are charged. The scheduler's own polling and
housekeeping are not charged.

*How it holds across cores.* Each core keeps one page: for each of 64 teams the time it has
given the team lately (halved every 64 ms). Only the core itself writes it. A team's use of the
machine is the sum over the cores, which each core adds up at its own tick and adds its own
charges to at once. No LOCK: plain 8-byte loads of counters with one writer, each page with its
halving epoch, by which a reader scales what it reads.

A core picks, among the teams that have a ready thread on it, the one with the least
use / share; then that team's thread. Time follows the team, not the core, so a moved thread
needs no state moved.

What this gives is **max-min fairness over where the threads are**. A team that can run on
fewer cores than its share is the one with the least use there, so it gets those cores whole,
and the others divide the rest by their shares. What it cannot give: CPU on a core where the
team has no thread. A service of four processes that were all put on one core can use one core,
whatever its share; processes do not move, and `pickLeastLoadedCore` starts its search for a
team's services at `teamId % cores`. That is placement, not sharing, and is left alone here.

*Error bound.* A core decides at least every q = 1 ms, on sums at most d = 1 ms old, and at
worst all N cores decide on the same old sum. So two teams that compete on a core differ by
at most N (q + d) of CPU time in use / share. With a memory of about 92 ms (half-life 64 ms)
that is (q + d) / 92, about **3 points of the machine** between a team's share and what it
gets, over a second or more, whatever N is. This is a calculation; the simulator has to show
it (the test asks for 5 points). Urgent precedence (below) and `lexfsd`'s time are on top of
it. A load that changes is followed within a few 100 ms.

*Silence.* A team that was silent has little use recorded, so it goes first until it has
caught up: at most about 45 to 90 ms with two equal teams, once. It cannot gain by pausing:
what it gets back is never more than it left, as the counters only forget (to be tested).
Catching up must not shut the others out: a team with a ready thread that has had no CPU **on
any core** for 4 ms x (sum of the shares of the teams ready there / its own) is picked next,
8 ms with two equal teams. It is asked of the whole machine, so that the rule does not give a
team that runs elsewhere a part of a core that max-min gives to another. Each page therefore
also says when its core last ran each team.

*Where it is picked.* In `popReadySlot`, with shares on:

1. critical threads, as today (no tenant has any: its ceiling is urgent);
2. core 0's daemons, as today;
3. a team that the rule above says has waited too long;
4. urgent threads of teams within their allowance, the team with least use / share first;
5. otherwise the team with least use / share.

Within the team: the eligible thread with the earliest deadline, as today, with the average
virtual time taken over that team's threads. The continuation of a slice holds only while its
team is still the one picked, so under contention a core may change teams every 1 ms tick.
While shares are on, a busy core keeps its 1 ms timer also when nothing else is ready there
(today it can run for long without one), or its use would reach the others late.

*Urgent allowance.* The grant's `urgent_pct` (`slaDiskSlotBudgetPct`, default 25), the same
number as for network and disk. A team's urgent threads go ahead of the order while its
use / share is under 1 + `urgent_pct` / 100 times that of the most starved team ready on the
core (plus 2 ms). Beyond that they count as interactive across teams: they wait for their
team's turn, and keep their weight within it. So urgency buys time of arrival, and at most a
quarter more than the team beside it gets: two equal teams, one all urgent, divide 56 to 44;
with five, four of them all urgent, the fifth still has 17 % of the machine where its share is
20. The system's urgent threads have no limit.

This is not how network and disk count it (urgent part of all that was carried). There, what
goes first is in a queue that drains; here threads can spin, and four teams with 25 % each
would take the whole CPU.

*System's reserve.* Critical threads and daemons stay ahead of everything, as today. The rest of
team 0 has share 400: at least 400 / (400 + the active teams' shares).

*`lexfsd`'s time counts against the team it serves.* Otherwise file calls buy CPU outside the
share. It stays first on core 0 (a delayed server delays everybody), but its CPU time is put
aside, and when the kernel takes its answers it is split over the teams of the requests
answered, in proportion to the times `lexfsd` reports, which the disk shares use already. Its
waiting for the disk is not CPU time and is not split. A server that reports no times is charged
to the system.

*Not charged to a team:* interrupts and polling (the network stack on core 0 among them), the
sealing process (its ring mixes all teams' frames; the network shares bound what each puts
there), and resource managers and other services, which pay with their own team's share for
what they do for callers. An interrupt during a team's thread is charged to that team.

*No cost while there is nothing to share.*

- A node that deploys no service never makes a service context: one test of that pointer in
  the picker.
- With services: nothing is added to the wake path (`enqueueReadySlot`). The picker, only with
  two or more ready threads, reads each one's team. A core that finds two teams among them
  publishes that; while any core has done so in the last 100 ms, shares are on. Otherwise no
  clock is read, nothing is charged and nothing is ordered by team.
- So with one team runnable the cost is one test, plus one 16-bit load for each ready thread
  in a list of two or more on a node with services. That is not zero; it is measured.
- Each core looks at the others' flag at its tick: N reads a millisecond.

*State.* One page a core, made when shares first come on (none on a node without tenants;
without memory the core schedules as today). The pointer, the flag and the stamps go into bytes
of `CoreLocal.padHotGs` that nothing uses, through accessor functions, and the page is read as
words. Then **the state mark does not change**, and a live upgrade works. This is safe only
because nothing here is handed over: a new kernel frees the page it finds and starts from
nothing, which costs some 100 ms of exactness, and an older kernel ignores the bytes (and
loses a page a core at each rollback). The other
way, named fields and a typed page, changes the mark, and nodes would have to reboot for this
upgrade. The shares and allowances reach the cores as for disk: from core 0's list of the
grants, which `lexplex` gives again after a swap.

A team id above 63 is already refused: by `SET_SERVICE_CTX` with `-EINVAL`, by `lexctl` and
by LexPlex when the grant is made ("grant.yaml requires team and team_id (1..63)"), and only
1..63 is published to the kernel.

*Baseline and measurement.* The reference is `58bf80ae`, on one and four vCPUs.

| what | how |
|---|---|
| system call | `getpid` in a loop |
| switch | two threads, and two processes, `sched_yield` on one core |
| wake | futex ping-pong on one core and across cores; a timer wake's lateness |
| fork + exit + wait; thread create + join | loops |
| network | loopback UDP, TCP, connect; `urgent_latency.py` between two guests |
| files | 4 KiB write, create + close + unlink, lock, open + close; reads with 8, 60, 120 threads |

Each in three set-ups: no service contexts; two teams deployed, one running; two teams
contending. The first two must not differ from the baseline; the third is the price of sharing
and is reported.

Code placement moves these by up to a few percent (the fork finding, section 11). So:
instructions per operation from a QEMU TCG plugin, which placement cannot change, are the test
for "no added work"; times are the means over both kernels built at four or more placements
(`LXL_PADB`), builds alternating, the old kernel run twice as a control. A difference smaller
than what the old kernel's own placements show is reported as not distinguishable.

*Tests.*

- The sharing logic in its own module (`kernel/cpuq.lxl`), driven in the simulator by N
  pretended cores and a pretended clock: 1 thread against 100; shares 3:1; a team that fits on
  one core beside one on all; every thread urgent beside an interactive team; a team that
  pauses and returns, also timed to the halving and to the tick; 63 teams; the system beside
  them; threads that move, start and end; grants that change; counters of one core halved and
  of another not yet; random runs that check the bound and the longest wait after each step.
- The host test of the scheduler in `test_kernel_subsystems.py` passes unchanged.
- `benchmarks/cpu_shares.py`, two service contexts as in `disk_shares.py`: a hostile team of 32
  and 120 urgent threads that spin and wake each other, beside a well-behaved team with 1 and 4
  threads and a system process. Reported before and after: each team's CPU seconds, the
  well-behaved team's wake latency p50 / p99 / longest, its throughput, and the same with the
  hostile threads on file calls (`lexfsd`).
- Upgrade and rollback under load, to and from this kernel.

*What makes this risky.*

- The picker is one function for all classes, donations and slice continuation, over a single
  per-core virtual clock. A mistake there starves somebody. With one team it must take exactly
  today's decisions; the simulator checks that against today's picker on random input.
- The virtual clock is over all ready threads of all teams. A waking thread is placed by it, so
  within a team the order can differ a little from what the team alone would have.
- Sharing rests on every change of thread being seen. To be verified path by path.
- `popReadySlot` already walks the ready list three times; a team with a thousand ready threads
  makes each pick long, for everybody. Shares do not bound that.
- The kernel does not preempt itself: one team's long system call (a large fork or exec) holds
  the core until it returns, whatever the order says.
- A donation (`lexfsd`, a pipe's peer) raises a thread's weight within its team only. Across
  teams it can happen over pipes or loopback only towards a server, and no lock in the kernel
  is held across a switch.
- SMT: shares count time on a logical CPU. A busy sibling slows the other whoever owns it.

**Step 5 as built** (`kernel/cpuq.lxl`, `popReadySlotAmong` in `kernel/tcb.lxl`). Where it
differs from the design:

- Named fields in `CoreLocal` and a typed page, so **the state mark changes**
  (`7afc869766ef1230` to `8bd90c96ca834000`): upgrading from a kernel before this needs a
  reboot.
- Three places change the thread: `scheduleNext` and the two direct handoffs between a file
  server and its client. All pick by `sched.nextReady`.
- Each counter is one word, halving epoch above and amount below, so no reader sees it torn.
- With shares on a busy core keeps its 1 ms timer; with services and shares off it looks up
  every 10 ms.
- A LexVM guest's time is charged to its thread, as the way out of a guest ends in
  `scheduleNext` (read in the code, not measured).

*Measured* (`benchmarks/cpu_shares.py`, QEMU/KVM, virtual-only, 4 vCPUs, one round): beside a
team of 32 or 120 spinning urgent threads, the other team's sleepers woke at most 3.6 ms late
at p99 and 4.7 ms at worst, and it had at least 13.9 ms of CPU in every 10 ms (of 40).

*Open, simulator only:* beside a team that sleeps 90 ms and bursts 30 ms, the longest wait is
about 30 ms, the burst's length, and not under 10 ms: the team is owed what it did not use.

*Checked on the kernel 2026-12-28* (same test, one round, old kernel beside new, virtual-only).
Sleep-then-burst is the same as before shares: p99 about 30 ms when the waiting team also has
busy threads (0.7 to 1.6 ms when it only has sleepers). Beside a hostile team that marks all
its threads urgent, the other team gets about 44 % of the machine, not 50 %: the hostile one
kept the 25 % lead that its urgent allowance gave it (with both interactive, 50 %). Since then
a team's urgent threads may lead by `urgent_pct` / 5 percent (`URGENT_LEAD_DIV`; network and
disk count it as before): 5 % at the default, and the other team gets about 49 %.

A compiler fault was met and is fixed: at `-O` the native backend could drop a load that the
loop pass had hoisted and read its initializer at each use, after common subexpressions had put
there a `var` that changes in the loop (`x64gen.lxl`, `rereadable`;
`tests/compiler/opt/reread_counted_field.lxl`). The kernel built by the old and the new
compiler is the same.

## 11. One live kernel upgrade after another

Found 2026-12-27, and also on main: a second live upgrade can kill the node. The new image
is copied over `0xffffffff82000000` while the running kernel executes there. Reproduced
with `tests/test_kvm_e2e.py --only 19c` on `b170e68d`: the second swap ends in a corrupted
panic.

The loader has three more faults on the same path. It reuses the pages that are mapped, so
`.bss` keeps the old kernel's bytes, a page that was writable stays writable, and the old
image's tail stays mapped. And a core takes the swap message wherever it reads it, also in
the middle of a system call, which is then neither finished nor made again.

### The switch

The new image is never copied over anything. It is staged in frames of its own, with page
tables of its own, and the switch rewrites the eight page directory entries that cover
`0xffffffff82000000` to `0xffffffff83000000`.

1. **Stage**, on core 0, while everything runs. Check the whole image. Allocate its frames,
   zeroed, copy the file's bytes, and build its page tables with the final protections.
   Failure here frees it all and changes nothing.
2. **Hold**, in the old kernel. Each core is told, and stops at the top of its scheduler,
   where nothing is half done. A held core still answers TLB shootdowns and reads its
   inbound rings, and runs no program. If they are not all held within 2 s, core 0 lets
   them go and gives up. Nothing has been changed.
3. **Switch**, in a trampoline that lies outside every image, in a page of its own, with
   interrupts off. It has an IDT of its own, so an NMI does not go into an image that is
   being replaced, and a machine check halts. All cores arrive, core 0 writes the eight
   entries, every core flushes all of its TLB, global entries and every PCID included
   (CR4.PGE off and on, which also serializes), and enters the new kernel. Nothing in here
   can fail or wait for anything but the other cores in here.
4. **Enter**. Each core writes the vectors and loads the shared IDT again. Core 0 frees the
   old image's frames.

The trade against copying into place, which was the first proposal: the rendezvous is the
same. The cores are stopped for eight stores and a flush, however large the image, and the
old image is whole until the switch. Two link addresses used in turn would need no
rendezvous for the copy, but every release would be two images and whoever upgrades would
have to know which one a node runs. Not taken.

**No way back after the switch.** The old image's frames are freed. Keeping them would cost
about 2.7 MiB for good, and going back after the new kernel has run would hand the old one
state it may not read. A failure before the switch leaves the old kernel running. Going
back to the former version is another upgrade, which LexPlex does.

Memory: during the swap, one image more (about 2.7 MiB). For good: the trampoline's two
pages and one page table, from the first swap on.

### What is handed over

`CORE_SCHEMA` stayed 3 while the layout of `CoreNet` changed. A number to remember is
replaced by a mark computed when a kernel is built (`scripts/state_mark.py`): a hash of
the declarations of every type the kernel reads from memory it did not just make
(`CoreLocal`, `Tcb`, the ring messages, every typed view of physical memory, and all that
these contain), of the constants those declarations use, of the message numbers, and of
the layouts the compiler gives the roots. It is in the image's header and in the running
kernel. An image with another mark, or none, is refused.

The header's version is 4, so a kernel built before this refuses these images, and these
refuse its: **upgrading to this needs a reboot.** The mark covers layouts, not meanings: a
field that keeps its type and means something else still has to be seen by a person.

### What LexPlex says

`ROLLED_BACK` only when the canary said it had swapped back. `REFUSED`, with the reason,
when its kernel would not take the image and runs what it ran. `ROLLBACK_FAILED` when it
runs the new kernel and could not go back. `CANARY_LOST` or `NODE_LOST` when a node did
not answer: what it runs is not known.

### As built

As designed. The loader is `elf.stageKernelImage`, the hold is `sched.holdForSwap` and
`sched.coordinateSwap`, the trampoline is `lxl_swap_tramp` in `boot/trap.S`, the rest is
`kernel/hotswap.lxl`. `/proc/lexkernel` has `swap_refused=` with a word for the reason, and
a kernel swapped in says how long the cores were stopped and how many lexfs requests it was
handed.

Two smaller things came with it. A swap message is urgent, so that a core busy in a program
takes it. `OP_HOTSWAP_ACK` is gone: the cores answer in bytes of the trampoline's data page.

Numbers, QEMU/KVM, virtual-only. Quiet machine, one computing thread a core, first swap,
five runs each, medians:

| | `b170e68d` | now |
|---|---|---|
| longest stall a thread saw, 1 core | 3.0 ms | 3.1 ms |
| longest stall a thread saw, 4 cores | 3.0 ms | 3.1 ms |

The stall is core 0's system call, which stages the image. All cores are stopped together
for 7 to 18 us on 1 core and 14 to 100 us on 4. Before there was no such time: each core
went over on its own, which is what let one run the image while another wrote it. Under
load (gate 19c) a thread waits 10 to 60 ms for its turn with or without a swap.

In gate 19c's swaps the new kernel was handed up to 32 requests with the server, 61 in the
ring, 72 in the overflow pages and 49 lock requests waiting. Every one was answered once:
the data is as written, the counters the locks guard add up, `e2fsck` is clean.

Fork was 1.7 % slower after this (16.84 to 17.12 us a fork and wait, 30 rounds). It executes
26 more instructions of 86,764, so it was where the code lay: the Lexell code follows
`trap.S`, and the compiler's object asks for only 16-byte alignment, so a change of size there
moved every function inside its cache line. 32 bytes added to the old kernel and nothing else
cost the same. `trap.S` now ends on 64 bytes. With that the no-change shift costs nothing, and
old and new kernel are equal over four placements of the functions (+0.7 and +0.8 % against
the old kernel as it was built). Placement still moves fork by up to 1.8 % either way, as
other shifts of the same source show; the kernel as built is 1.3 % above the old one as built,
which happens to lie well.

Still open:

- The kernel parks 64 waiting lock requests on a mount and answers `EAGAIN` to the next.
  Older than this, and the same on main.
- On 4 cores, `waitpid` from a thread said `ECHILD` and `connect` from a thread said
  `ENETUNREACH` in some runs, without any swap and on `b170e68d` too. Found by the load of
  gate 19c, which now does both from where it works. Not looked into.
- Guests of LexVM during a swap are not tested.
