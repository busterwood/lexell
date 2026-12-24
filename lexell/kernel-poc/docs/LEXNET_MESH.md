# LexNet Phase 2: sealed traffic between nodes

Status, 2026-12-24, branch `feat/lexnet`: built (M2, M3 and M4 of section 9). The
measurements of section 8 are still to be written down.

## 1. What it must do

- Service traffic between two nodes cannot be read, altered, forged or replayed by
  anyone on the network. That includes the stale NACK, which today closes a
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
| Ports 9440 (Raft), 9441 (gossip), 9444 (keys, new) | Encrypted already, and the keys depend on them |
| Ports 9442 (API) and 9443 (HTTP ingress) | The nodes must be able to talk when sealing is down. Requests on 9442 are signed, not secret: service logs and deployment specs cross it in clear, as today |
| ARP, ICMP, IPv6 | Nodes know each other by IPv4 address only |

The exemption goes by port number alone, so no tenant may use one of these ports on the
wire: `netpol` refuses a connect or send by a tenant to 9440..9444, and to a VIP whose
target is one, and `bind` refuses it those ports. A service may still have one of them as
the port of its virtual address, which the wire never carries. A tenant therefore cannot
reach a server outside the cluster on 9443 or 9444 either. A clear answer from an exempt
port is taken only where a TCP connection to that port exists.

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

The kernel keeps the list apart from the process. For a peer on it, TCP waits longer than
usual, because keys may have to be made again: data in flight is given up after 66
retransmissions, at least 30 s, and a SYN after 3.6 s, never more than 500 ms apart.
Elsewhere nothing has changed (data 6 retransmissions, about 2.5 s on a LAN; SYN 0.28 s).

| Event | Result |
|---|---|
| Process dies | Its rings are freed. Frames for sealed nodes are dropped, so TCP sends them again. `lexplex` starts a new process and new exchanges; traffic is back within a few hundred ms |
| `lexplex` dies | The process ends too, when its pipe closes. A returning `lexplex` starts a new one |
| A peer restarts | It has no keys, so it dials or asks. Our old key is dropped when the new one is in use |
| Port 9444 blocked | The keys in use go on working. A node whose process is new gets no traffic until it is unblocked |
| Clear packet from a sealed node | Dropped, except on the exempt ports |
| Ring full | The send is refused as it is when the NIC's ring is full, and tried again |
| Older version on a node that has `1` | It gets no service traffic. That is on purpose: `lexctl admin mesh off <node>` first |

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
- `lexctl admin mesh off <node>` writes `0`, which the leader never writes over;
  `mesh on <node>` removes it, and the leader writes `1` after a new exchange (one from
  before says nothing about what the node runs now). Operator only, `POST /nodes/mesh`.
  `admin nodes` and `/status` show each node's state.
- When all members have `1`, the leader sets `lexnet_require_src_slot`: the source slot
  can be trusted then, because it arrives sealed. A member without `1` (off, or a new or
  older one) lifts it.

## 8. Cost

Every packet between nodes makes one more copy and passes through another process.
Per packet that is about 1 us for AES-GCM and the copy, by estimate, and up to two
wake-ups when the system is idle. To measure, before and after, between two nodes:

- round trip of 1 byte and of 16 KiB; connect; throughput of one connection and of 16;
- the same with one core per node, where the process shares core 0;
- traffic inside a node, which must not change.

If traffic between nodes becomes much slower, the user decides.

## 9. Slices

| Slice | Proof |
|---|---|
| M1 Benchmark between two nodes, and the cost of sealing one packet | Numbers for today's kernel |
| M2 `user/lexmesh.lxl`: seal, open, keys, replay window, without I/O. Built | `user/lexmesh_test.lxl`, run by `tests/test_lexnet_sim.py`: altered in every byte, replayed, reordered, too old, wrong key, wrong address |
| M3 Kernel: rings, sealed-node list, submit and receive hooks, `lexplex mesh`. Built | `tests/test_lexnet_mesh.py`, two KVM nodes with 2 and 1 CPU and a hostile network between them: nothing in clear to a sealed node; forged packets ignored; altered, replayed, reordered; process killed under load; no leaked frames |
| M4 Port 9444, supervision by `lexplex`, Raft list, `lexctl admin mesh`. Built | Gate 63 in `tests/test_lexplex_3node.py`, three KVM nodes: mixed with the version before and upgraded; nothing known or in clear on the switch; new keys and killed processes under load; 20 s without keys; off and on; reboot. `user/lexmesh_plan_test.lxl` for who dials and what the leader writes |
| M5 Measurements, docs | Section 8 |
