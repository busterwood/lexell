# LexNet Phase 2: sealed traffic between nodes

Status, 2026-12-24, branch `feat/lexnet`: built (M2 to M5 of section 9), not merged to
`main`.

## 1. What it must do

- Service traffic between two nodes cannot be read, altered, forged or replayed by
  anyone on the network. That includes the stale NACK, which on `main` closes a
  connection for whoever sends one (D10).
- If the sealing process dies, traffic between nodes stops and then recovers. It
  is never sent in clear.
- A cluster can be upgraded node by node.
- Traffic inside a node, and to and from outside the cluster, does not change.

## 2. What is sealed

Every IPv4 TCP and UDP packet between two nodes that both support it, whether it
goes through a VIP or straight to a node's address. LexWire alone would not do: UDP
to a VIP, and a service that connects to `node:port`, do not use LexWire.

Not sealed:

| Traffic | Why |
|---|---|
| Ports 9440 (Raft) and 9444 (keys) | Encrypted already, and the keys depend on them |
| Ports 9441 and 9442/udp (gossip) | `lexplex` seals its own gossip with a key that Raft holds (9442/udp, [LEXPLEX_CONTROL_ENCRYPTION.md](LEXPLEX_CONTROL_ENCRYPTION.md)). Liveness must not depend on the sealing process. 9441 carries the old form, signed and **not encrypted**, and only while a node is older |
| Ports 9442 (API) and 9443 (HTTP ingress) | The nodes must be able to talk when sealing is down. Requests on 9442 are signed; `lexplex` seals its own calls between nodes itself ([LEXPLEX_CONTROL_ENCRYPTION.md](LEXPLEX_CONTROL_ENCRYPTION.md)), without the sealing process. A client without a session is in clear |
| ARP, ICMP, IPv6 | Nodes know each other by IPv4 address only |

The exemption goes by port number alone, so no tenant may use one of these ports on the
wire: `netpol` refuses a connect or send by a tenant to 9440..9444, and to a VIP whose
target is one, and `bind` refuses it those ports. A service may still have one of them as
the port of its virtual address, which the wire never carries. A tenant therefore cannot
reach a server outside the cluster on 9443 or 9444 either. A clear answer from an exempt
port is taken only where a TCP connection to that port exists.

Port 9445 is closed to tenants in the same way, though it is sealed: a kernel takes a
datagram from 9445 to 9445 for another kernel's LexWire, with the source slot, class and
stale notice it names. `lexplex` refuses to deploy a tenant service on 9440..9445.

Who sends from outside the cluster is no tenant. Clear LexWire, data and stale notice
alike, is therefore taken only from the address of a node of the cluster that does not
seal (`lwClearFrom`); anything else is dropped without an answer. With every node sealing,
none is taken at all. The nodes are those in the table of external addresses, which
`lexplex` publishes before it starts a service or listens for one, and again when the
membership or an address changes, also when the rest of a new table (address list, rules)
cannot be had. A new node's LexWire is dropped by a node that has not heard of it yet, and
its TCP sends again.

Without a table LexWire is taken from anybody, as long as no node seals and `lexplex` has
not said that there are other nodes (a bare kernel with only `SET_VIP`, a single node, the
time before `lexplex` starts). `lexplex` says so before its first try to publish the list:
if that fails, clear LexWire is dropped and counted until a try succeeds, which `lexplex`
logs and repeats twice a second (`tests/test_lexnet_named_only.py`).

Without sealing, a host that can send with a node's source address is still believed.
What comes out of a sealed packet has the address of the node whose key opened it, and
the inner packet carries no address, so a node cannot speak for another. LexWire does not
go over IPv6, and nothing there reads it.

## 3. Packet

```
Ethernet | IPv4 | UDP 9445->9445 | outer header 16 | sealed: inner header 16 + TCP/UDP segment | tag 16
```

Outer header: magic `0x4c58`, type `0x02`, a spare byte, the receiver's key number
(u32), a counter (u64). Inner header: the LexWire header that exists today, with
type data, stale, or `0x03` for a packet that did not use LexWire; its QoS byte
then holds the IP protocol. The service, its slot and the ports are inside the
sealed part. The addresses and the packet's length and DSCP mark stay visible. An IPv4
packet with options to a sealed node is dropped.

Cipher: AES-256-GCM, as on the Raft channel. The nonce is the counter. The
associated data is the outer header and both addresses, so a packet cannot be sent
on to another node.

A TCP segment or UDP datagram to a sealed node may be 1,424 bytes with its header. A
LexWire segment holds 1,360 bytes of data, so it still fits. Plain TCP carries 1,388 bytes
a segment as before, and less when there are SACK blocks to send, which must fit too
(1,360 with three). A UDP datagram may hold 1,416 bytes; a larger one is refused with
`EMSGSIZE`. Plain TCP to a sealed node loses segmentation offload.

## 4. Who does it

Ring 0 has no vector registers, so it cannot run AES-NI, and keys do not belong
there. A process of its own seals and opens: `lexplex mesh <ip of this node>`, the same
binary, started by `lexplex` with a pipe each way. It holds the keys, in its memory only.
Its main thread stays on core 0, where alone the rings can be set up, and reads keys from
standard input; a worker cell, which the kernel places on another core if there is one,
does the sealing. `lexplex` waits for its `ready`, numbers each run, and starts it again at
once when it ends (more slowly, up to 2 s apart, if it keeps ending).

```
core 0 (owns the NIC)                      lexplex mesh's worker
  frame to a sealed node  --> out ring -->   seal   --> done ring --> NIC
  sealed frame from NIC   --> in ring  -->   open   --> done ring --> TCP/UDP input
```

- The existing bridge (`NetBridge`) stays as it is. It stands in for a NIC, has 16
  slots, and its process owns all traffic. The mesh gets its own shared memory:
  two rings of 256 slots of 2 KiB, 1 MiB in all (system call 1475 with flags 3). The
  result goes back into the same slot, and the process passes it on by moving an index.
- A TCP frame for a sealed node is built in its ring slot from the start, so what is to be
  sealed is already in its place. Other frames are copied there.
- The kernel writes the outer addresses itself, after sealing. It reads each length
  once and checks it. A faulty process can lose or spoil packets, not write
  elsewhere or send to other machines.
- All sends end in `submitEthTx` of `net.lxl`. The check is there, so no path is missed:
  is the destination a sealed node, and the port not exempt? Then the frame goes to the
  ring, with its checksum completed.
- The polling is the kernel's: for 1 ms after sealed packets, core 0's idle loop spins
  longer before it halts. The process does not spin: with nothing to do it sleeps in
  system call 1482, which also tells core 0 that slots have come back.
- An acknowledgement to a sealed node is held back for the next segment, the answer or the
  next tick, `TCP_NODELAY` or not: it costs as much to seal as a segment.

## 5. Keys

`user/lexplex_mesh.lxl` does the sessions, `user/lexmesh_plan.lxl` decides who and when.
Sessions of two more kinds give each pair the keys for `lexplex`'s own calls
([LEXPLEX_CONTROL_ENCRYPTION.md](LEXPLEX_CONTROL_ENCRYPTION.md), section 4); those keys are
not the process's.

- One session per exchange, on port 9444, with the handshake that Raft uses (hybrid
  ML-KEM and X25519, both certificates checked) under names of its own
  (`LEXPLEX-MESH-...`): neither a Raft session nor a mesh one can be completed as the
  other. The first encrypted message of each side is `LEXMESH1`, the node's id and what
  is wanted. The id must be the certificate's, and the address that of that member.
- Of two nodes, the one with the lower address dials. The higher one, when it needs keys
  (its process is new, or a key is worn), opens a session that only asks. So two
  exchanges between a pair never cross, and one runs at a time. A newer session accepted
  from a peer takes over from an older one: only the newest may give the process a key.
- Data keys are not derived from the handshake. Each side makes its receive key at
  random, with a random nonzero number, gives it to its own process (`recv`), and only
  then sends it to the other, which puts it in force (`send`) and says so (`live`).
  A sender therefore gets a key only once the receiver holds it.
- **An old receive key goes only 30 s after the sender has left it**: after a packet
  sealed with a newer one, or the sender's word that it uses one. An exchange that does
  not come to its end leaves the key in use in place.
- **A key belongs to one run of the process at each end.** If a process is new, the
  exchange that began before is thrown away. A new run has no keys, so no counter is ever
  started twice with one key, which would break AES-GCM. Keys are not logged, stored or
  put on a command line.
- A new key every hour (`mesh_rekey_ms` in the configuration), or after 2^40 packets (the
  process says `worn`). Failed sessions are tried again after 50 ms, doubling to 2 s.
- The port takes sessions from members' addresses only, 8 at a time and 2 from one node,
  each with 3 s. Frames of a handshake, here and on Raft's port, are bounded by 64 KiB.
- Replays: a window of 2,048 counters per key. A packet is marked as seen only after
  its tag has been checked.

## 6. The list, and failure

Raft holds `mesh/<node>` in its meta catalog: `1` sealed, `0` off, nothing: not yet. Two
nodes seal when both have `1`; each gives the kernel the others' addresses. The list
follows from Raft alone, never from whether keys exist: blocking port 9444 stops traffic,
it never puts it in clear. On start, `lexplex` sets the list from what it has committed
before it starts the API, the ingresses, failover or anything else of a service, and it
sets it again every half second (a kernel may be hot-swapped under it). A member that is
removed leaves the list. A node that is down, or whose process or `lexplex` is, stays.

A node that was away, or is new, has an old list or none until Raft has caught up, while
the leader can already push routes to it. So until it has once applied all that a leader
had committed (`RaftNode.caughtUp`; a lone voter has nothing to catch up with), and while
the kernel refuses its list, `lexplex` gives the kernel no route to any service (they are
recorded, and go in then) and `/local/spawn` answers 503 after 5 s. The list is also set
before the routes of the same state. A rebooted node in a cluster without a quorum
therefore serves nothing until there is a leader. Once caught up, a node is behind the
others only by the usual heartbeat.

The kernel keeps the list apart from the process. For a peer on it, TCP waits longer than
usual, because keys may have to be made again: data in flight is given up after 66
retransmissions, at least 30 s, and a SYN after 3.6 s, never more than 500 ms apart.
Data that could not leave at all, because this node's process was down, is not given up
for that. Elsewhere nothing has changed (data 6 retransmissions, about 2.5 s on a LAN;
SYN 0.28 s).

| Event | Result |
|---|---|
| Process dies | Its rings are freed. Frames for sealed nodes are dropped, so TCP sends them again. `lexplex` starts a new process and new exchanges; traffic is back within a few hundred ms |
| `lexplex` dies | The process ends too, when its pipe closes. A returning `lexplex` starts a new one |
| A peer restarts | It has no keys, so it dials or asks. Our old key is dropped when the new one is in use |
| Port 9444 blocked | The keys in use go on working. A node whose process is new gets no traffic until it is unblocked |
| Clear packet from a sealed node | Dropped, except on the exempt ports |
| Ring full | The send is refused as it is when the NIC's ring is full, and tried again |
| Older version on a node that has `1` | It gets no service traffic. That is on purpose: `lexctl admin mesh off <node>` first |

**Datagrams are lost in two windows** in which TCP just sends again, and UDP, syslog
included, does not. None of this happens without sealing:

- while one node of a pair seals and the other has not applied that yet, about a
  heartbeat when a cluster forms or after `mesh on`: what the one behind sends in clear is
  dropped by the other. Gate 50 lost its first syslog message in one run, presumably so;
- from the start or the death of a sealing process until the exchange with that peer is
  done, both ways (in gate 63 connections stood still for up to 0.3 s after the process
  was killed, TCP's retransmission included).

**Failover does not depend on sealed traffic.** Leases, fencing and the leader's view of
who is alive use gossip (9441 and 9442/udp) and the API (9442), which the mesh does not
seal (`lexplex` seals its gossip and its calls there with keys of its own), so a restart of
the sealing process cannot start a failover. This holds for the default ports: a
`gossip_port` outside 9440..9443 (sealed gossip goes to the port after it) or an `http_port`
outside 9440..9444 is sealed, and a restart longer than
the lease (250 ms; a node counts as gone after 120 ms without gossip) would then count.
The witness (9446) and a service's replication are sealed: while keys are missing a write
waits, and a promotion that falls into that time is tried again.

## 7. Upgrade, and turning it off

- A node that can seal runs the process and listens on 9444. The leader writes
  `mesh/<node> = 1` for a member without an entry once it has had an exchange with it
  (for itself: once its process runs). Raft is authenticated, so nobody on the network
  can keep two nodes from sealing by blocking a port.
- An older node answers on no 9444 and stays unsealed. Traffic with it goes on as before.
  Upgraded, it dials or asks at once. While the leader is an older node, nothing new is
  written; a new leader does.
- Sealing starts for connections that are already open too: the segment size is
  worked out for each send.
- where the cluster requires encrypted control traffic ([LEXPLEX.md](LEXPLEX.md)),
  `mesh off` is refused unless the node is under `lexctl admin control off`;
- `lexctl admin mesh off <node>` writes `0`, which the leader never writes over;
  `mesh on <node>` removes it, and the leader writes `1` after a new exchange (one from
  before says nothing about what the node runs now). Operator only, `POST /nodes/mesh`.
  `admin nodes` and `/status` show each node's state.
- When all members have `1`, the leader sets `lexnet_require_src_slot`: the source slot
  can be trusted then, because it arrives sealed. A member without `1` (off, or a new or
  older one) lifts it. The key changes nothing that is refused: a route with `allow_from`
  always requires the slot, so that a node older than `allow_from` cannot call it over TCP.

## 8. Cost

**QEMU/KVM guests on one machine, not real network hardware.** Every packet between
nodes is copied once more and passes through another process: AES-256-GCM takes about
0.33 us for 1,396 bytes and 0.12 us for 60 (`user/lexmesh_test.lxl`, one core of the
host), and an idle system needs up to two wake-ups.

Two nodes of 2 CPUs, clear and sealed, medians of 4 rounds. The machine was shared with
other work, so single rounds spread widely:

| | clear | sealed | |
|---|---|---|---|
| Round trip, 1 byte | 53.8 us | 82.8 us | +54 % |
| Round trip, 16 KiB | 166.5 us | 208.1 us | +25 % |
| Connect | 165.0 us | 202.7 us | +23 % |
| UDP round trip | 57.0 us | 94.2 us | +65 % |
| Throughput, 1 connection | 1,285 Mbit/s | 992 Mbit/s | -23 % |
| Throughput, 16 connections | 1,198 Mbit/s | 1,517 Mbit/s | +27 % |

One CPU per node, where the process shares core 0 (change from clear to sealed): 1 byte
+5 %, 16 KiB +22 %, connect +42 %, UDP +42 %, 1 connection -25 %, 16 connections -20 %.

Nodes that do not seal pay nothing that can be measured: the kernel before and after the
mesh, 2 CPUs, medians of 6 rounds:

| | before | after |
|---|---|---|
| Round trip, 1 byte | 53.8 us | 53.5 us |
| Round trip, 16 KiB | 166.2 us | 165.1 us |
| Connect | 164.8 us | 161.4 us |
| UDP round trip | 57.0 us | 56.6 us |
| Throughput, 1 connection | 1,274 Mbit/s | 1,314 Mbit/s |
| Throughput, 16 connections | 1,199 Mbit/s | 1,187 Mbit/s |

Memory, on 3 nodes (gate 47): `lexplex` grows from 14.3 to 16.4 MiB, one more 2 MiB
chunk of heap and about 0.1 MiB besides, under a budget of 18,000 KiB. The sealing
process has 13.2 MiB resident.

## 9. Slices

| Slice | Proof |
|---|---|
| M1 Benchmark between two nodes, and the cost of sealing one packet | Numbers for today's kernel |
| M2 `user/lexmesh.lxl`: seal, open, keys, replay window, without I/O. Built | `user/lexmesh_test.lxl`, run by `tests/test_lexnet_sim.py`: altered in every byte, replayed, reordered, too old, wrong key, wrong address |
| M3 Kernel: rings, sealed-node list, submit and receive hooks, `lexplex mesh`. Built | `tests/test_lexnet_mesh.py`, two KVM nodes with 2 and 1 CPU and a hostile network between them: nothing in clear to a sealed node; forged packets ignored; altered, replayed, reordered; process killed under load; no leaked frames |
| M4 Port 9444, supervision by `lexplex`, Raft list, `lexctl admin mesh`. Built | Gate 63 in `tests/test_lexplex_3node.py`, three KVM nodes: mixed with the version before and upgraded; nothing known or in clear on the switch; new keys and killed processes under load; 20 s without keys; off and on; reboot; a node with no state and no Raft that is pushed a route. `user/lexmesh_plan_test.lxl` for who dials and what the leader writes; `user/lexraft_caughtup_test.lxl` for when a node counts as caught up |
| M5 Measurements, docs. Built | Section 8 |
