# Team Shares: CPU, Disk and Network

*[← Back to LexPlex Overview](../../../LEXPLEX.md) · [LexKernel Overview](../../../LEXKERNEL.md) · [Networking](networking-and-lexwire.md)*

When several teams run on one machine and more than one of them wants the same thing, shares
decide who goes first. Shares exist for three things: the CPU, the file server that serves the
disk, and what a node sends on the network.

The order is always the same:

1. **Between teams**, by the team's `share`.
2. **Within a team**, by the priority class (`latency-sla`, `interactive`, `batch`).

A share is not a speed limit and not a reservation. A team that is alone gets everything, and a
team that was silent has saved nothing up. Everything here is **per machine**: there is no
cluster-wide share.

---

## 1. The settings

Central IT sets a team's share in its `TeamGrant`:

```yaml
# payments-grant.yaml
team: payments
team_id: 1                     # 1..63
pub_key_file: ./keys/payments.pub
ttl_sec: 31536000              # how long the grant holds; 3600 (one hour) if left out
max_memory: 512M
max_replicas: 8
max_tasks: 64
max_qos: latency-sla
uid_base: 20000
share: 300                     # 1..10000; 100 if left out
urgent_pct: 25                 # 0..100; 25 if left out
```

```bash
lexctl admin grant issue -f payments-grant.yaml
```

A grant is issued again to change it. The new numbers reach each node's kernel through the
cluster's catalog; services do not have to be deployed again.

| Setting | Range | Default | What it does |
|---|---|---|---|
| `share` | 1..10000 | 100 | The team's weight against other teams, for CPU, disk and network. |
| `urgent_pct` (or `sla_disk_pct`) | 0..100 | 25 | How far the team's urgent (`latency-sla`) work may go ahead of other teams. The two names are one setting; giving both with different values is an error. |
| `max_qos` | `latency-sla`, `interactive`, `batch` | `latency-sla` | The highest class the team's services may be deployed with. |

Mind `ttl_sec`: **a grant with no `ttl_sec` expires after one hour.** After that the team cannot
deploy, and the access to other teams' services that its grant allowed ends
(see [Networking](networking-and-lexwire.md#3-who-may-connect-to-a-service)).

## 2. What the system gets

The operator's services and the system itself (the cluster's own traffic among it) count as one
team with a share of **400**. They have no urgent limit. In the CPU, `critical` threads and the
system daemons of core 0 (the file server among them) go before every share.

So with two teams of `share: 100` and the system all busy, the system has four sixths and each
team one sixth.

## 3. Priority classes

A service runs in one of four classes: `critical` (the system's), `latency-sla` (urgent),
`interactive` or `batch`. `qos:` in `lex.yaml` names it.

```yaml
services:
  - service: authorizer
    binary: ./authorizer
    port: 8080
    qos: latency-sla
```

- **A service that names no class is `interactive`**, a team's and the operator's alike. If the
  team's grant allows no higher than `batch`, it is `batch`. A deploy that asks for more than the
  grant allows is refused (`QOS_DENIED`). A team's service that was deployed without a class by
  an older version got the highest class its grant allowed: **it becomes interactive at its next
  deploy**. Name `qos: latency-sla` to keep it urgent.
- **The class deployed is a ceiling.** A program may lower its class and come back up to it,
  never above: not with `setpriority` or `ioprio_set` (which succeed where they would on Linux,
  and give at most the ceiling), not with `lexkernel`'s `setEnclave` or a native-ring request,
  and not in a child, a thread, a program it `exec`s or one that `lexctl exec` starts in the
  service. `getpriority` and `ioprio_get` still answer what was asked for. A service deployed
  `latency-sla` returns to it with `setEnclave(lk.QoS.LatencySla, ...)`; `setpriority` with a
  negative nice and `IOPRIO_CLASS_RT` are refused to a team's program.
- **Urgent traffic** raises the receiver only if it belongs to no service. A service has its own
  class already.
- **A team is never `critical`.** A grant with `max_qos: critical` counts as `latency-sla`, as
  does an operator's `qos: critical`.
- A service reaches no other service's priority, as it reaches none of its signals.

The classes weigh **`latency-sla` 4 times `interactive`, and `interactive` 8 times `batch`**.

`/proc/<pid>/enclave` shows the class (`qos`) and, in a service, the ceiling (`ceiling`).

## 4. CPU

**When it applies:** when threads of more than one team wait for the same cores. A machine on
which one team at a time wants the CPU schedules as if there were no shares.

- Between teams, the CPU goes to the team that has had the least for its share, **over the whole
  machine**, not core by core. What a team used is forgotten with a half-life of 64 ms.
- Within a team, the scheduler chooses by class as usual.
- A team gets CPU only on cores where it has threads. Threads mostly stay on the core they
  started on, so a team whose threads sit on few cores may get less than its share.
- **Urgent work** (`latency-sla`) may run ahead of the team's share by `urgent_pct` / 5 percent
  (5 % with the default, 20 % at most), plus 2 ms of burst. Beyond that it waits for the team's
  turn like the rest.
- **No team is starved.** A team with a waiting thread that no core has run for 4 ms × (sum of
  the shares of the waiting teams ÷ its own share) goes next. For two equal teams that is 8 ms.
  This is about the team getting some CPU, not about how soon each of its threads runs.
- The file server's time is charged to the team it serves.
- **Not counted:** interrupts and polling, and the process that encrypts traffic between nodes.
  A logical CPU counts as one, also when it shares a physical core with another. A long system
  call is not interrupted.

**Limit:** a team that sleeps and then bursts can delay a thread of a busy neighbour about as
long as the burst, about **30 ms**, although the neighbour as a team still gets some CPU.

## 5. Disk

What is shared is **the time of the file server** (`lexfsd`), which does the file system's work.

**When it applies:** when requests of two teams, or two classes, reach the server within about a
second of each other.

- Between teams by `share`; within a team by the class of the calling program.
- Urgent requests may go ahead by `urgent_pct` of the server's recent time, plus 2 ms.
- While others wait, a long read is served in pieces of 256 KiB, and long writes in pieces too.
- While two teams use the server, a team with more than 2 MiB of writes not yet on disk has to
  write them out itself at its next write.
- A team that is alone, after two have used the server, may have up to 512 KiB ahead.
- Locking, closing and exit do not wait for a turn; their time is still counted.
- No program is refused because too many wait.

**Not covered:**

- What is answered from the kernel's caches, without asking the file server.
- Mounted user-space file systems and drivers (resource managers): served in the order of
  arrival.
- Raw block devices. Their queues only keep `batch` work to 24 of a core's 32 request slots.

## 6. Network

When teams have more to send than a node's network card takes, the card is shared by team,
not by connection: a team with a hundred connections gets no more than a team with one.

- Of two teams that both wait, one with `share: 300` sends three times as much as one with 100.
- **Urgent data** (`latency-sla`) may go ahead for `urgent_pct` of the link's recent bytes, plus
  64 KiB. Beyond that it is sent like the team's interactive data, out of the team's own share:
  calling everything urgent gets a team nothing more.
- Within a team the classes are weighted as above. A connection's class is that of the service it
  goes to; a program that is `batch` stays `batch`.
- A datagram cannot wait. One of a team that is ahead of its share while others wait is refused,
  as when the card's queue is full (`EIO`).
- **The share is of what each node sends.** It is not a share of what a node receives: other
  nodes' senders are not slowed for it. It is also no share of a queue outside the node: what is
  already on its way, at the switch or at the receiver, is served as it comes, and one connection
  still sends no more than its window in each round trip.
- Retransmissions and acknowledgements are counted but never held back. Traffic within a node
  (loopback), ARP, ping answers and LexWire's own handshake are neither limited nor counted.

### A slower network behind the card, and speed limits

Shares decide who goes next where the node's own network card is the slowest place on the way.
If the switch or the provider's limit is slower, the queue forms there, where nobody knows teams
or classes. Two optional settings keep the traffic within a speed. **Both limit what a node
sends, not what it receives.**

- **`link_mbit`**, a line in the node's `lexplex.conf`: what the node may send, in Mbit/s
  (1..1000000). Leave it out for no limit; a value outside the range stops `lexplex` with an
  error.

  ```
  link_mbit=940
  ```

  Set it **a little below the real speed**, some 5 %: only then does the queue form in the node,
  where shares and priorities hold, and not behind it. With it, shares also hold between
  encrypted and unencrypted traffic. It takes effect when `lexplex` starts.
- **`cap_mbit`**, a field of a service in `lex.yaml` (`capMbit` in a deploy request): what the
  service may send from each node, in Mbit/s (1..1000000). All its replicas on one node share it.

  ```yaml
  services:
    - service: exporter
      binary: ./exporter
      cap_mbit: 200
  ```

  Deploy the service again to change the cap, or without the field to remove it.
  `lexctl rollback` keeps it. A node takes caps for at most 128 services, and a deploy of one
  more is refused.
- A cap gives no right to a share, and a capped service holds up no other.
- Counted is what goes on the wire: headers, encryption and Ethernet's framing included, and
  also retransmissions and acknowledgements. A program sees some 4 % less than the setting as
  its data.
- A datagram ahead of its time is refused (`EIO`). The node's link speed never refuses the
  operator's and the system's datagrams, or a team's urgent ones within its allowance. A team's
  flood of datagrams takes the team's share, and may leave the same team's own connections very
  little of it.
- A cap is on what the service's own sockets send. What a client outside gets through an ingress
  port or the HTTP ingress is sent by `lexplex`, which the cap does not limit.

## 7. What shares do not cover

- **Memory** is not shared by weight. A team has the `max_memory` of its grant, and that is all.
- **Received traffic** is not shared or limited.
- **Across machines** there is no share: each node shares its own CPU, disk and link.
- **Other things** (kernel locks, the switch, a remote server) are not scheduled by team.

## 8. Upgrades and older nodes

- A node older than team shares refuses a grant that names `share`
  (`TEAM_GRANT_SIG_INVALID`). Grants without it are as before.
- Older nodes ignore `link_mbit` and `cap_mbit`. A node whose kernel is older than its `lexplex`
  says so in its log and runs without them. While the leader is older, a deploy drops
  `cap_mbit`: deploy the service again after the upgrade.
- After a live kernel upgrade or rollback while the node runs, `lexplex` gives the new kernel the
  link speed, the caps and the teams' shares again.
- Moving to the first kernel with these features from an older one **needs a reboot**: the live
  upgrade is refused. See [Upgrades](networking-and-lexwire.md#12-upgrades-and-older-nodes).

## 9. Trying it

The share and pacing code also runs on a development machine, with simulated nodes, clock and
links and without a virtual machine:

```bash
python3 lexell/kernel-poc/tests/test_lexnet_sim.py
```

The design, with the reasons and what was measured, is in
[`LEXNET_PLAN.md`](../../kernel-poc/docs/LEXNET_PLAN.md).
