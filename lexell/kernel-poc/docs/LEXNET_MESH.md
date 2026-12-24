# LexNet Phase 2: sealed traffic between nodes

Status, 2026-12-24, branch `feat/lexnet`: the sealing itself and the kernel's side of it
are built (M2 and M3 of section 9). The key exchange, the supervision by `lexplex`, the
list in Raft and `lexctl admin mesh` are not (M4): until then only a test gives the kernel
its list of sealed nodes and the process its keys.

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

The exemption goes by port number alone: a service that listens or connects on one of
these ports speaks in clear. To limit it to the node's own sockets is not built. A clear
answer from an exempt port is taken only where a TCP connection to that port exists.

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
there. A new process seals and opens: `lexplex mesh <ip of this node>`, the same binary (to be
started and watched by `lexplex`, M4). It holds the keys, in its memory only. Its main
thread stays on core 0, where alone the rings can be set up, and reads keys from standard
input; a worker cell, which the kernel places on another core if there is one, does the
sealing.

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

The key exchange is not built (M4). The process takes `recv`, `send` and `drop` lines
on standard input and answers each once it is in force.

- `lexplex` will run the handshake that Raft uses (`authClientTcp`, hybrid ML-KEM and
  X25519, both nodes' certificates checked) on a connection of its own, port 9444.
  Raft's connection is not touched: a rekey there would risk an election.
- The first encrypted message on it must be a magic such as `LEXMESH1`, so that a Raft
  session cannot be taken for a mesh one.
- Data keys are not derived from the handshake. Each receiver makes its receive key at
  random, with a random key number, hands it to its own process, and then sends it to the
  other side over the encrypted session. `lexplex` passes keys to the process through a
  pipe.
- A sender therefore gets a key only once the receiver holds it, so a change of keys loses
  nothing. Old receive keys are kept for 30 s.
- New keys every hour, or after 2^40 packets.
- **A key is never given to a second process.** A new one would start its counter at
  zero again and repeat nonces, which breaks AES-GCM. After a crash all peers get new
  handshakes.
- Replays: a window of 2,048 counters per key. A packet is marked as seen only after
  its tag has been checked.
- Handshakes with one peer are tried again after 50 ms, doubling to 2 s. The port
  handles a few at a time, because each costs a signature check.

## 6. Failure

The kernel keeps the list of sealed nodes apart from the process. It is set by
`lexplex` and stays when the process dies.

| Event | Result |
|---|---|
| Process dies | Its rings are freed. Frames for sealed nodes are dropped, so TCP sends them again. A new connection to one is not made: the kernel gives up an unanswered SYN after 0.28 s, as it does for any silent host. One with data in flight is given up after six retransmissions, about 2.5 s on a LAN, and the peer is not told: the process must be back, with keys, before that. `lexplex` will start a new process and run the handshakes (M4) |
| `lexplex` dies | The process ends too, when its pipe closes. A returning `lexplex` starts a new one |
| A peer restarts | It has no keys, so it dials. Our old key is dropped when the new one is confirmed |
| Clear packet from a sealed node | Dropped, except on the exempt ports |
| Ring full | The send is refused as it is when the NIC's ring is full, and tried again |

## 7. Upgrade

Not built (M4).

- A node that can seal listens on 9444. The leader tries every node, and writes
  `mesh/<node> = 1` to Raft for each handshake that succeeds. Raft is authenticated,
  so nobody on the network can keep two nodes from sealing by blocking a port.
- Two nodes seal when Raft has both. Until then they talk as they do today.
- Sealing starts for connections that are already open too: the segment size is
  worked out for each send.
- When all members are in the list, the leader sets `lexnet_require_src_slot`. The
  source slot can be trusted then, because it arrives sealed.
- Going back to an older version on a node: `lexctl admin mesh off <node>` first.
  Without it that node gets no service traffic. That is on purpose.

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
| M4 Port 9444, supervision by `lexplex`, Raft list, `lexctl admin mesh` | Capture on the switch has no known text; process killed under load; keys changed under load; old and new nodes mixed |
| M5 Measurements, docs | Section 8 |
