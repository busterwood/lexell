# LexPlex: encrypting control traffic

All the steps of section 9 are built (3: client sessions, `user/lexplex_session.lxl`; 4: the
pair keys, in `user/lexplex_mesh.lxl`; 5: calls between nodes sealed with them,
`user/lexplex_peer.lxl`; 6: sealed gossip, `user/lexplex_wlm3.lxl`; 7: requiring it,
`user/lexplex_control.lxl`). How to turn it on and off: [LEXPLEX.md](LEXPLEX.md). Section 1 is the state read from the code
on 2026-12-28, before step 1 (branch `feat/lexnet`, 8a433949). "Sealed" means LexMesh ([LEXNET_MESH.md](LEXNET_MESH.md)); it protects data
between nodes, when `mesh/<node>` is `1` at both ends.

## 1. What is on the wire today

| Channel | Carries | Protection today |
|---|---|---|
| 9440 Raft, node to node | the catalog: grants, sealed secrets, `team_master_key`, gossip key, specs | Mutual certificates, hybrid ML-KEM and X25519, AES-256-GCM, sequence numbers. Good |
| 9444 mesh key exchange | data keys | The same handshake. Good |
| 9445 sealed data | all other traffic between sealed nodes | AES-256-GCM, replay window |
| 9441 gossip, UDP broadcast | role, term, leader, load, liveness | HMAC-SHA-384 with one group key (rotated hourly). Not encrypted. **No replay protection**. Any node can speak as any other |
| 9442 API, node to node | `/local/spawn` (arguments, uid, net rules), `/exec` commands and output, `/logs`, `/vip/sync`, `/lease/*`, `/kernel/apply`, `/svc/*` | Request signed (hybrid). **Clear**. Responses not authenticated |
| 9442 API, client to node | **secret values** both ways, **session tokens**, deploy specs, exec output, logs, images | Signature or bearer token. **Clear**. The client does not authenticate the node |
| 9442 public GETs | `/health`, `/metrics`, `/cas/manifest`, `/cas/chunk` (team images, to anyone who has the hash) | None |
| Failover `POST /promote` to a standby's replication port | a generation number | **None.** Sealed with the mesh; otherwise only the kernel's LexNet rules |
| 9446 witness; 5140 syslog (UDP); service replication | digests; events; database pages | None of their own; sealed with the mesh. The syslog collector takes any datagram |
| 9448 LexWatch | tenant logs, metrics, profiles | In a cluster of several nodes it listens on the node's address (since f7e400a5): **plain HTTP**, an HMAC over a timestamp. Federation needs one shared secret file (`LEXWATCH_AUTH_SECRET_FILE`); without it each node makes its own secret |
| 9443 HTTP ingress, DNS :53, SNTP, alert webhooks | tenant data, names, time, alerts | Not control traffic between nodes. SNTP (optional) and DNS are unauthenticated |

The worst of it:

1. **A session token is a 300 s master key in clear.** `lexctl` mints one for every image
   upload. Whoever reads it has the caller's full rights on that node: for an operator,
   read any secret, `exec` in any service, deploy, remove, `mesh off`, shut down.
2. **Secret values cross in clear** (`POST /secrets`, `GET /secrets/<team>/<key>`).
3. **A signature does not name its destination.** A captured request works once on every
   other node for 60 s, `/auth/session` included (that yields a new token). The nonce
   cache has 4,096 entries per node; above about 68 signed requests a second, or after
   a restart, a request can also be replayed to the same node.
4. **Replayed gossip keeps a dead node alive**, which stops failover.
5. **A forged `"ok":true` to `/lease/renew`** keeps a cut-off primary unfenced.
6. If the RNG fails, the session key becomes 32 bytes of `0x5a`. It should stop instead.

Already there to reuse: a node key pair (Ed25519 + ML-DSA) with a certificate signed by
the cluster root (`cluster_pub`); `authClientAs`/`authServerAs` (handshake under a protocol
name) and AES-GCM framing in `lexdb_repl_net`; `lexplex_mesh`/`lexmesh_plan` (who dials,
key hand-over, rekey, retry); the replay window of `lexmesh.lxl`; the Raft-held gossip key.
`lib/tls.lxl` has TLS 1.3 with X25519MLKEM768, but only X.509 with classical signatures.

**LexKernel's `getrandom` is a real generator now.** It was SplitMix64, whose output can be
run back to its state, so a handshake nonce seen in clear gave the keys drawn after it. It is
now ChaCha20 with fast key erasure, one state per core (`kernel/rng.lxl`). One condition stays:
a machine with no `RDSEED`, `RDRAND` or `virtio-rng` has guessable keys, and everything here
rests on them. Such a node says so (`rng_secure=0` in `/proc/lexkernel`); do not count its
traffic as protected.

## 2. Recommendation

**`lexplex` seals its own control traffic in user space, with the mesh's handshake, AEAD
and replay window. No kernel change, no new port, no new primitive.**

- Gossip and the API must not depend on the sealing process: it restarts in hundreds of ms,
  a node counts as gone after 120 ms without gossip, and a lease lasts 250 ms.
- Ports other than 9441 and 9442 stay the mesh's job (syslog, witness, `/promote`,
  replication, LexWatch). Nothing new is built for them.

Alternatives, not chosen:

- Remove the mesh's exemption for 9441/9442: a few kernel lines, but failover then hangs
  on the sealing process, clients stay clear, and the host dev cluster gets nothing.
- TLS from `lib/tls`: standard clients work, but it needs a second PKI, its certificates
  are not post-quantum, and it is more code in a process that is short of memory.
- Sign everything harder and encrypt nothing: stops replay, leaves secrets readable.

## 3. Threat model

Protected against someone who can read, inject, change, replay, reorder or drop packets
between nodes or between a client and a node: reading control traffic; forging or replaying
requests, responses and gossip; impersonating a node to a client.

Not protected against: a compromised node or root on one; a stolen operator or team key;
blocking traffic (it fails closed); sizes and timing; what lies on disk (the Raft store
holds `team_master_key` in clear).

## 4. Keys

**Node to node.** Each ordered pair has a random 32-byte AES-256-GCM key with a 4-byte key
number. They are made and handed over in a 9444 session, as mesh data keys are (receiver
makes it, sender takes it, says `live`), under a new message kind, and stay in `lexplex`'s
memory. New key every hour or after 2^40 messages; the old receive key goes 30 s after the
sender has left it. A restarted `lexplex` has no keys, so no counter is reused. Removing a
member drops its keys at once, and rotates the gossip key (today it stays up to 1 h).

As built (step 4): message kinds 3 (exchange) and 4 (ask) beside the mesh's 1 and 2, in the
same kind of session, kept in a `lexmesh` store under `rec.peerSlot(node id)`. They need no
sealing process and `mesh off` does not touch them. The interval is `mesh_rekey_ms`. A node
opens one such session at a time, and none while one for the sealing process is under way,
so that handshakes do not add up in memory. A new member that does not dial waits 100 ms
before it asks. A node that closes on such a session has an older `lexplex`: it is tried
again after 30 s, and dials or asks itself once upgraded. The older node logs each try.
`/status` has `pairKeyPeers` and `pairKeyExchanges`, `/metrics` `lexplex_pair_key_peers`,
`lexplex_pair_key_exchanges_total` and `lexplex_pair_key_failures_total`. The gossip key
on removal is step 6.

**Gossip** keeps the Raft-held group key and broadcast. Each sender derives its own key:
SHAKE256("LEXPLEX-GOSSIP-V3", group key, sender id, random 8-byte boot salt).

**Clients** have no node certificate. A session starts with a server-only form of the Raft
handshake: the client sends nonce and hybrid KEM public key; the node answers with its id,
public key, certificate, ciphertext and a signature over the transcript. The client checks
the certificate against `cluster_pub`, which it must have pinned (`~/.lex/cluster.pub`;
`lexctl team create` writes it beside the team key). No trust on first use. The client still
signs each request, and the signed payload includes the transcript hash, so the request
is good on this session only. Node identity keys and certificates are not rotated here.

As built, `lexctl` takes the pin from the first of: `--cluster-pub FILE` or
`$LEX_CLUSTER_PUB`; `cluster.pub` beside the signing key; `~/.lex/cluster.pub`;
`cluster_pub` in a node's own `lexplex.conf`; and, for an operator only, the public half of
the operator's key, which is the cluster root when `admin keygen` made the cluster.
`lexplex ctl` takes `--cluster-pub`, its conf, then the operator's key. None of these comes
from the node that is being checked. `admin keygen` writes `cluster.pub`, and `admin keygen
--team` writes it beside the team key, from `--cluster-pub`, the cluster's keys in the same
directory, or `~/.lex/cluster.pub`.

## 5. Framing

**API, node to node** (port 9442 as before; the first 4 bytes tell it from HTTP):

```
"LXC1" | type | 0 | sender id u16 | key number u32 | counter u64 | length u32
records of at most 16 KiB of plaintext, each followed by a 16-byte tag
```

The plaintext is the HTTP request as today. Nonce = counter and record index. AAD = the
header, the receiver's id and "request". The response uses the responder's key, and its AAD
also holds the request's sender, key number and counter, so it answers that request only.
The counter goes into the 2,048-wide window only after every tag has been checked. No
extra round trip. Signatures stay.

**API, client.** After the handshake, the same records on the connection, one counter per
direction, several requests per session. An unauthenticated hello costs the node a KEM
operation and a signature. A node does one at a time: the computation never parks its task,
so no counter is needed (at most 4 at once was proposed). The hello is read before it, so a
client that sends half a hello holds nobody up. The node drops a session that is idle for
10 s, or that sends anything that is not its next request.

**Gossip**, `WLM3`, about 100 bytes: magic, sender, epoch, boot salt, incarnation (start
time), counter | sealed: today's fields and the send time | tag. A receiver takes a higher
incarnation, or the same with a higher counter, and drops a send time more than 60 s off.
Left open: a receiver that has itself just restarted can be fed a recording under 60 s old.

As built (step 5). Every call of one node's `lexplex` to another's on 9442 goes through
`lexplex_peer.lxl`: `/local/spawn`, `/local/remove`, `/vip/sync`, `/lease/init`,
`/lease/renew`, `/lease/stopped`, `/logs`, `/exec`, `/rules`, `/svc/down`, `/svc/promoted`, `/kernel/apply`,
and the LexCAS fetch of manifests and chunks. One connection a call. The node that is
called takes a signed request only if it is signed as the node whose key sealed it
(`X-Lex-Auth-Node`), with role `peer`. The leader writes `ctl/<node>` = `1` one second after
that node has said, at the end of a pair key exchange, that it takes sealed calls (a
`lexplex` from before closes instead); the second lets the other nodes make their keys
with it. It writes over no entry and deletes those of nodes that are no members.
`/status` has `sealedCallPeers`; `/metrics` `lexplex_sealed_call_peers`,
`lexplex_sealed_calls_total`, `lexplex_sealed_calls_no_key_total`,
`lexplex_sealed_requests_total`, `lexplex_sealed_requests_dropped_total` and
`lexplex_clear_peer_requests_total` (another node's signed requests that came in clear).

Still in clear between nodes after step 5:

| What | Why |
|---|---|
| A call to a node with no `ctl/` entry: an older version; a new or just upgraded node for about a second; every node while the leader is older | The upgrade needs it (section 6). Not where encryption is required |
| Gossip as `WLM2`, UDP 9441 (not encrypted, can be replayed) | Sent only while a member is older; where required, only for a node under `control off` |
| `POST /promote` to a standby's replication port, the witness, syslog, service replication, LexWatch | The mesh's job (section 2): sealed when `mesh/` is `1` at both ends, clear when it is off |
| Tenant traffic (HTTP ingress 9443, services) | Likewise; not control traffic |

A node's calls to its own address (a leader reporting to itself) are plain HTTP that does
not leave the node.

**Rolling a node back** to step 4 or older: it cannot open sealed calls. Run `control off
<node>` first (step 7).

As built (step 6). `WLM3` is a datagram of 116 bytes, sent as often as `WLM2` (a 10 ms sleep
a turn; about 50 a second measured) to **UDP 9442** (`gossip_port` + 1; TCP 9442 is the
API), not to 9441. A LexKernel socket holds one datagram, so a node's `WLM2` would take the
place of its `WLM3` before it is read, or the other way about. Every kernel already closes
9440..9445 to tenants and leaves 9440..9444 unsealed, so `gossip_port` must be 9440..9443
for that to hold for both.

- For the same reason each port has a task that takes a datagram as it arrives. Until step 6
  `lexplex` read its socket once a turn, about every 20 ms, so of two peers' datagrams one
  was often lost, and by their phases the same one for a long time. Three nodes rolled one at
  a time from step 5 (QEMU, virtual-only; "silent" is 120 ms or more without gossip from a
  node that is up):

  | Cluster | Times silent | Longest |
  |---|---|---|
  | All step 5, 60 s (two runs) | 455, 494 | 1.2 s |
  | One node rolled, 30 s | 280, of which 1 seen by the new node | 2.5 s |
  | Two nodes rolled, 30 s | 101, all seen by the old node | 1.1 s |
  | All step 6, 60 s | 1 | 163 ms |
  | All step 6, after restarting each node, 30 s each | 1, 3, 3 | 347 ms |

  A killed node was found silent by both others after 115 to 142 ms. After restarts, step 5
  had silences of 1 to 2 s between nodes that were up in 5 of 6; step 6 had none of 1 s or
  more in 6. So step 6 made false silences rare but not impossible.
- The cause of those left was the one-datagram socket. Each peer sends every 11 ms or so.
  When two peers' datagrams reached a node in one pass over its network card, the second
  replaced the first before `lexplex` could run, and with equal periods the two stayed in
  step for many turns (about one datagram in ten was lost so). A LexKernel UDP socket now
  keeps what arrives, in order, up to 16 KiB, and drops what finds no room. Silences of
  120 ms or more between nodes that were up, three nodes, each killed and booted again once
  in a run of 178 s (QEMU, virtual-only; host load 0.3 to 10 on 16 CPUs):

  | Kernel | Watched | Datagram reached the node, not read | Host stalled or busy |
  |---|---|---|---|
  | One datagram | 396 s | 26 | 14 |
  | Queued | 752 s | 0 | 5 |

  The ones left, of about 0.7 s, were the host's: a plain process beside the VMs that
  samples every 20 ms stopped for as long. A node on a kernel from before still holds one
  datagram. Clusters of more than three nodes were not measured.
- A silence of gossip alone moves no service. A primary's lease is renewed over its own
  connection to the leader: with the primary's gossip cut at the switch for 3 s, no node was
  promoted and no primary fenced.
- A node sends `WLM3` from its start, and `WLM2` too while a member's `ctl/` level is under 2
  (and until it has read its members). From level 2 the others do not believe a sender's
  `WLM2`. The leader writes the level that a node has said, and only upwards.
- The incarnation is the start time in ms, or one more than the last start's (kept in
  `gossip_incarnation` in the node's database directory) if the clock is behind that.
- A receiver forgets a sender's count after 120 s without a packet taken from it. All that
  was sent before is then more than 60 s old, and a node that was wiped and whose clock is
  behind is heard again.
- A node whose clock is more than 60 s from a receiver's is **not heard** by it, so it counts
  as gone. The receiver logs it once. Clear gossip had no such limit.
- A new group key for a removed member: the leader's key says for which members it was made
  (`for=`), and a leader that finds one of them gone makes another, with `floor=` its epoch.
  A receiver takes a key from before the floor for 1 s more, while the others get the new
  one. A key from an older leader says neither, and is replaced once.
- `/metrics` has `lexplex_gossip_sealed_peers` (members whose `WLM2` is no longer believed)
  and `lexplex_gossip_stale_total` (replayed or too far off the clock);
  `lexplex_gossip_auth_failures_total` counts the forged, as before. A node from before
  step 6 counts nothing of `WLM3`: it does not listen on that port.

What can still be replayed: `WLM2`, until the sender's level is 2 (about a second after the
last node is upgraded, or after a cluster forms); and a packet under 60 s old to a receiver
that has just restarted. A packet that was lost on the way to a receiver, and is handed to it
before a later one gets there, is taken, once.

**Rolling a node back** to step 5 or older once its level is 2: the others neither send it
`WLM2` nor believe its own, so it is reported dead and hears nobody, until `control off
<node>` (step 7). Rolling every node back is not affected.

## 6. Upgrade without an outage, then require

1. Roll the new version over the nodes. Each accepts clear and sealed on 9442, and `WLM2`
   and `WLM3`. While any member is old, a new node sends both gossip formats.
2. Once the leader's exchange with a node has succeeded, it writes `ctl/<node>` (as for
   `mesh/<node>`), with the level that node offers: 1 takes sealed API calls, 2 also sends
   `WLM3`. From level 1 peers send to it **sealed only**; from level 2 they ignore its
   `WLM2`. There is no fallback: blocking 9444 cannot get a request sent in clear.
3. Upgrade the clients; give team users `cluster.pub`. An old cluster is reached with an
   explicit `--clear`; without it, `lexctl` never sends in clear. Upgrade every node before
   the clients: while one node is old, a new client needs `--clear`.
4. `lexctl admin control require` (operator only, over a sealed session). Refused unless
   every member is at level 2. Commits `control_required=1`.

Before a single node is rolled back: `lexctl admin control off <node>`. A node reads the
committed flag from its store before it opens 9442. A new or wiped node needs
`control=required` in its configuration (new clusters get it from `keygen`).

As built (step 7).

- `control require | allow-clear | off <node> | on <node> | status` (`lexctl admin control`,
  `lexplex ctl control`; `GET` and `POST /control`). Operator only; a change only on an
  encrypted session. Raft holds `control_required` (`1` or `0`) and, for an excepted node,
  `ctl/<node>` = `0`.
- **Effective:** what Raft says, and while it says nothing, the node's `control=required`
  line. Both `keygen` commands write that line, so a new cluster requires from the start.
  `control` takes `required` or `optional`; a node with any other value does not start. The
  flag is followed before the API port is opened.
- `require` is answered by the leader, and refused while a member is not at level 2, is
  `off`, or does not have the mesh on. The reply names them.
- **Required, a node takes in clear** `GET /health`, `GET /metrics`, and its own calls to its
  own address (signed with its own key, from that address). All else is answered
  `403 ENCRYPTION_REQUIRED`, counted (`lexplex_clear_requests_refused_total`) and audited. No
  session token is made or taken in clear, not even where clear requests are.
- **It sends** nothing in clear to another node: a call to a node with no `ctl/` entry yet is
  sealed too, and one to an address that is no member is not made. `WLM2` is neither sent
  nor believed.
- **`off <node>`** excepts one node, both ways: calls to and from it are clear, `WLM2` is
  sent for it and believed from it, its unsigned image fetches are answered, and it takes
  clear requests from anyone. `mesh off` is refused while required, except for such a
  node. `on` deletes the entry, and the leader writes the level that the node says. It is
  refused while the node's mesh is off.
- **Keys come late.** A new cluster, or a restarted `lexplex`, has its pair keys after up to
  about 2 s. Before this step such calls went in clear. Now a call that allows 2 s or more
  (deploys, removal, logs, `exec`) waits up to 3 s for its key; a shorter one, such as a
  lease renewal, fails as before. Without that, 4 of 6 deploys made right after a new
  development cluster was up failed with `no pair keys`.
- `/status` has `controlRequired`; `/metrics` `lexplex_control_required`.
- Gossip that arrives before a node has its first group key is dropped and no longer counted as
  forged. Since step 6 it could reach 4 at start-up, over gate 61's limit of 3, in about 1 run
  in 3.
- The way back was tried on three QEMU nodes (virtual-only) under `require`: a node put
  under `off` was rolled back to step 6 and to step 5, took a deploy, logs and a removal
  there, was upgraded and put `on` again. The step 5 node counted only two live nodes in 3
  samples of about 100 (its receive fault, above); the others counted three throughout. A
  node with no `control` line that restarted refused clear requests from its first answer.
  Not tried: an older node as the Raft leader.

## 7. What fails closed

- No key for a peer with a `ctl` level: nothing is sent; counted and logged.
- Unknown key, bad tag, replayed counter, truncated records: dropped and counted.
- Required: a clear request is refused and closed, except `GET /health` and `/metrics`
  (so `curl` and old clients no longer work); `WLM2` is dropped.
- A client that cannot verify the node sends nothing.
- A pair without keys cannot renew leases, so the primary is fenced, as in a partition.
  So exchanges start as soon as peers are known. Keys in use outlive a blocked 9444.
- Way back: `lexctl` on a node's console uses a client session, which needs no pair keys,
  and `control allow-clear` needs only Raft.

## 8. Cost

- CPU: AES-256-GCM, 0.12 us for 60 B and 0.33 us for 1,396 B (QEMU, virtual-only), so
  about 0.5 ms for a 2 MiB deploy body. Gossip is 100 packets/s per node: negligible.
- Latency: none added between nodes beyond sealing. A client session costs one round trip,
  one KEM and one hybrid signature and check: 1.4 to 1.5 ms of CPU for both ends on one
  machine (hosted, native); on the 3-node KVM cluster a `/status` on a new session took
  3.3 to 4.0 ms against 1.2 to 1.9 ms in clear (virtual-only). `lexctl` uses a session again
  for requests that follow within 5 s.
- Memory: gate 47 allows 18,000 KiB (17,000 until 2026-12-28), `lexplex` was 16.4 MiB with the mesh, and the heap
  grows in 2 MiB chunks. Expected (unmeasured): under 100 KiB resident for keys, windows
  and code, plus two 16 KiB buffers per open connection. Records exist so that no second
  2 MiB buffer is ever needed. Every step runs gate 47.
- Measured with step 3: gate 47, which sends in clear, 16,916 KiB (16,908 before). A node
  holds about 2.2 MiB more once it has had 12 connections open at once, in clear, before
  step 3 as after it; sessions add some 0.3 MiB at most to that. Gate 47 does not load a
  node that way. (The node signs with its key under the lock: a clone of an `ML-DSA-87` key
  is 80 KiB, which each open session would have held.)
- Measured with step 4: gate 47, three runs, 16,916 to 16,964 KiB. A development cluster
  that replaced its pair keys every 200 ms for three minutes stayed at 16.9 MiB.
- Measured with step 5: gate 47, three runs, 16,944 to 16,948 KiB (and 16,984 once during the
  work).
- Measured with step 6: gate 47, three runs, 16,968 to 16,980 KiB.
- Measured with step 7: gate 47, four runs, 16,996 to 17,060 KiB.

## 9. Steps (lines include tests; rough)

| | Step | Shippable result | Lines |
|---|---|---|---|
| 1 | `lexctl` signs uploads instead of using tokens (a signature per chunk); an RNG failure stops the node | Findings 1 (our client) and 6, no format change | 60 |
| 2 | Record layer module, no I/O: seal, open, window, both directions | Unit tested; used by nothing | 350 |
| 3 | Client sessions: node side, `lexctl` and `lexplex ctl`, `cluster.pub` | Secrets and operator traffic can be encrypted | 500 |
| 4 | Pair keys over 9444, metrics | Keys exist and rotate; not yet used | 300 |
| 5 | Peer calls sealed (`httpCallFor`, `lexcas` fetch, API accept and reply), `ctl/<node>` | Node-to-node API encrypted | 350 |
| 6 | Gossip `WLM3`; new gossip key on member removal; fix the 9441 claim in LEXNET_MESH.md | Gossip sealed, replay stopped | 250 |
| 7 | `control require`, `off`, `allow-clear`; config line; refuse tokens in clear; docs | No silent downgrade | 250 |

Step 3 comes before the peer steps because the client side carries the secrets.
Finding 3 closes with steps 3 and 5 (the request is bound to a session or a receiver).
Where encryption is not required, an attacker can still use clear HTTP against a node, and
`WLM2` while a member is old.

## 10. Testing

- Unit (with `tests/test_lexnet_sim.py`, as `lexmesh_test`): every byte altered, replayed,
  reordered, truncated, reflected, moved to another node or request, wrong certificate or
  root, old key after rekey, window edges, a response swapped between requests.
- Dev cluster on the host: mixed versions and roll, `require`, clear and old clients
  refused, wiped node, 9444 blocked (keys stay; a restarted node is fenced), recovery.
- Three KVM nodes (as gate 63, which has a hostile switch): a known secret, token and log
  line never appear on the switch; recorded gossip replayed after the primary is killed and
  failover still happens; recorded requests replayed to each node; forged `ok` to a lease
  renewal; failover times with sealing against without; gate 47 memory.

As built, the first of these is `tests/test_lexplex_wire.py`, not part of gate 63: the three
nodes of `scripts/lexplex-dev`, which require encryption as any new cluster does, on the
tests' virtual switch, which keeps every frame from the first boot. A grant, a team secret
set and read back, a service that reads it, its logs, an exec and an ffdc capture through
the leader for a service on another node, a session token made and used, and a rejected
request that a node reports to syslog. None of the secret, the token, the log lines or a
private key is in any frame, and no API call is in clear. The test then makes the cluster
clear on purpose (`allow-clear`, `control off` and `mesh off` for each node) and does the
same again: it has to find the secret, the log lines and a deploy argument both from the
client and between nodes, and the token from the client. Not covered: external syslog hosts,
which are outside the mesh, and traffic while a node restarts.

## 11. To decide

1. `require` also shuts out clear clients (`curl`, scripts, old `lexctl`), with `/health`
   and `/metrics` open. Decided: yes, as built.
2. Team users are handed `cluster.pub` once; no trust on first use. Decided: yes.
3. `require` also insists that the mesh is on everywhere (it covers syslog, `/promote`,
   witness, replication). Decided: yes, as built.
4. If gate 47 fails: raise the budget, or hold the feature until memory is trimmed. The
   budget was raised to 18,000 KiB on 2026-12-28, before step 4.
