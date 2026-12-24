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
| 5. EDT pacing | QoS byte and DSCP on the wire; unused `pacingRateBps`/`nextPaceTick` fields | No pacing; second virtio TX queue is set up but never used | Phase 3 |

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
  forging one.
- **D11.** Tenants share `127.0.0.1` with the host and each other. A listener on
  a port outside 9440-9442 and 30000-39999 is reachable by every tenant.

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
- Each route owns a 1,024-bit row of allowed source slots: 128 KiB for 1,024
  routes. `lexplex` compiles rows from `visibility` plus a new optional
  `allow_from: [service]`. Without it, today's team rules apply unchanged.
- The reserved 16 bits at LexWire offset 6 carry the source slot, so the
  receiver repeats the check at SYN. Until Phase 2 authenticates the header this
  guards against stale tables, not against a hostile machine on the network.
- During a rolling upgrade old nodes send 0. Receivers accept 0 until `lexplex`
  sets a "whole cluster upgraded" flag. A freed slot is not reused until every
  node has acknowledged a table without it.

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
| Host to VIP | Only per-VM `hostfwd` | S7: a host-side forwarder that skips dead nodes |

Limits:

- The simulator runs `net.lxl` and `netpol.lxl`, not system calls or cross-core
  messages. D2 to D5 live there, so the KVM probe stays a required gate.
- When a node dies, its established TCP connections die with it. Clients
  reconnect to the same VIP; they do not keep the old connection.
- Pacing must work without NIC launch-time support or multiple queues. It runs on
  the core that owns the NIC (section 3, point 5), not on a wheel per core.

## 5. Slices

Each slice is a commit that passes the listed gates.

| Slice | Files | Proof |
|---|---|---|
| S0 (done) | `tests/test_lexnet_policy.py` | Fails today with 9 mismatches |
| S1 One decision point: D1, D2, D3 | `netpol.lxl` (new), `syscall_net.lxl`, `proc.lxl`, `net.lxl`, `verify_abi.py` | Probe IPv6 and proxied denials pass, plus new `sendmsg` cases |
| S1b Simulator (4.6), directly after S1 | `tests/lexnet_sim/` (new), `lexell/tools/gate.sh` | 3 nodes, seeded loss, delay, reordering, partition and crash; same seed gives the same trace; under 1 s; the S1 decision table run through it |
| S2 Shared snapshot: D4, D5, D6 | `syscall_net.lxl`, `ring.lxl`, `proc.lxl`, `net.lxl` | Whole probe passes; table swapped in a loop under load, no leaked frames |
| S3 Failover ACL: D8 | `user/lexplex_runtime.lxl` | Gate 49 repeated with a team-owned service |
| S4 Socket side table and private loopback: D7, D11 | `net.lxl`, `syscall_net.lxl`, `tcb.lxl` | Two tenants on one port; tenant cannot reach a host listener; 600 sockets |
| S5 Service slots and `allow_from` | `tcb.lxl`, `syscall.lxl`, `netpol.lxl`, `net.lxl`, `user/lexplex_{conf,api,runtime}.lxl`, `cmd/lexctl.lxl` | Service A allowed, B in the same team refused, on one node and across nodes |
| S6 Same-node generation check, replica choice: D9 | `netpol.lxl`, `syscall_net.lxl`, `user/lexplex_runtime.lxl` | Three replicas each get a share; stale generation refused locally |
| S7 Developer cluster and ingress (4.6) | `scripts/lexplex-dev` (new), switch moved out of `test_lexplex_3node.py` | One command starts 3 nodes without root; host `curl` and `psql` reach a VIP; killing a node leaves new connections working |

S1 to S3 are fixes to a shipped guarantee and can merge to `main` on their own.
Regression set: `verify_abi.py`, `test_socket_migration.py`,
`test_net_packet_fuzz.py`, `test_lexplex_3node.py`, and a loopback connect and
round-trip benchmark before and after S1, S2 and S4.

## 6. Later phases

- **Phase 2, mesh.** Derive per-peer data keys from the existing Raft
  ML-KEM/X25519 handshake. Seal frames in a Ring-3 process between the kernel and
  the NIC, with the LexWire header as associated data and a replay window. This
  closes D10 and makes the source slot trustworthy. The sealing code takes frames
  and time as arguments, so the simulator can run it with forged, altered and
  replayed frames.
- **Phase 3, pacing.** First send `LatencySla` traffic on the unused second TX
  queue and measure. Add departure times for `BatchBg` only if that is not enough;
  the network tick is 1 ms, so finer pacing needs the deadline timer.

## 7. Decided

Private loopback (4.4) is the default for tenants with `SVC_ISO_NET` (user,
2026-12-24). A tenant that reached a host service through `127.0.0.1` must use a
VIP instead. There is no opt-out flag.
