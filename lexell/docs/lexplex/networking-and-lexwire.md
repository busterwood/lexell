# Networking: Who Can Reach What, DNS, Encryption and `LexWire`

*[← Back to LexPlex Overview](../../../LEXPLEX.md) · [LexKernel Overview](../../../LEXKERNEL.md) · [Team Shares](team-shares.md)*

The network of a LexPlex cluster is defined in software and enforced by each node's kernel.
There is no overlay, bridge, `iptables` rule or sidecar proxy to configure. This page says what
is allowed by default, how to change it, and where the limits are.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-lexwire-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-lexwire-light.svg">
  <img alt="Web Frontend on Server 2 connecting to Payments Service on Server 1 via LexWire: built-in routing table, 16-byte priority and version header, packet sizing for cloud networks, and rejection of stale versions" src="../charts/lexkernel-plex-lexwire-light.svg">
</picture>

---

## Defaults

| What | If you set nothing | Setting, and who sets it |
|---|---|---|
| Who may connect to a team's service | The same team, and the system | `visibility`, `allow_from` in `lex.yaml` (team) |
| What a service may connect to outside the cluster | Anything | `egress` in `lex.yaml` (team); zone list (operator) |
| Traffic from outside to a service | None | `ingress_port`, `expose_ingress`, `ingress_from` (team), within `allowed_ingress_ports` (grant) |
| A service's `127.0.0.1` | Private to the service | Not a setting |
| What a service may listen on | Its own `port` | `extra_ports` adds ports (team) |
| Traffic between nodes | Encrypted, on nodes that can | `lexctl admin mesh` (operator) |
| Speed limits | None | `link_mbit` (node), `cap_mbit` (service) |

The settings are fields of a service in `lex.yaml`, deployed with `lexctl up -f lex.yaml`. To
change one, deploy the service again. A rule that is left out of a new deploy is removed.

---

## 1. Names and addresses

A service with a `port` gets a **virtual IP** (VIP) in `100.64.0.0/10`, starting at
`100.64.0.10`. It stays the same when the service is deployed again. Each node answers DNS on
port 53, and `lexplex` writes `/etc/resolv.conf` into each container.

```yaml
# lex.yaml
team: payments
services:
  - service: authorizer
    binary: ./authorizer
    port: 8080
```

| Who asks | Name |
|---|---|
| A program of team `payments` | `authorizer` |
| Anyone | `authorizer.payments.lex`, `authorizer.payments.svc.lex` |
| An operator's service (no team) | `name.lex`, `name.svc.lex`, `name` |

Only IPv4 addresses are answered. A name resolving says nothing about whether you may connect.

`replicas:` runs that many copies on the service's one node (`target_node`), on consecutive
ports, and each new connection goes to one of them at random. A replica whose port does not listen
gets none. LexPlex does not spread a service's replicas over nodes, and does not choose by how
busy a node is.

## 2. Private localhost and ports

Each team service has **its own `127.0.0.1` and `::1`**. It reaches only its own listeners
there, and two services can listen on the same port. To reach another service, use its name.
A team container gets `127.0.0.1 localhost` in `/etc/hosts`.

- A team service may listen only on its own `port` (or on port 0, any free port), and on the
  `extra_ports` below. Other ports are refused with `EACCES`.
- Ports **9440..9445** are the cluster's: team programs can neither listen on them nor connect to
  them, also on a server outside the cluster. A deploy that names one is refused.
- Ports **30000..39999** of the cluster's own nodes, loopback included, are closed to team
  programs.

### More ports: `extra_ports`

A service that serves more than one protocol, such as a database with a door for each client
library, declares the other ports:

```yaml
services:
  - service: db
    rootfs: ./db-root
    entry: /bin/db-server      # for example LexDB with --tds and --tns listeners
    port: 5432
    extra_ports: [1433, 1521]
```

Each one behaves as `port` does:

- The service may listen on it, by TCP or UDP, on `0.0.0.0`, its virtual address, or its own
  `127.0.0.1` and `::1`.
- Others reach it as `name:1433`, from any node, under the same rules as `port`
  (`visibility`, `allow_from`), sealed between nodes as other service traffic is. It follows
  the service to another node: a redeploy, a rollback, a restart and a failover.
- **It is not exposed through ingress** to clients outside the cluster.
- Two services may name the same port, as they may the same `port`, also on one node. Each
  has its own virtual address and its own localhost.

Where it differs from `port`:

- A listen on **`::` or on the node's own address is refused** with `EACCES`. Listen on
  `0.0.0.0`.
- A program also reaches its own extra port at `127.0.0.1` when it listens on `0.0.0.0` or
  its virtual address (TCP). `getpeername` then shows another port, one of 39000..39999.
- With replicas, the callers of `name:1433` are spread over the replicas, as for `port`. They
  share one localhost: `127.0.0.1:1433` reaches the one that listens there, or else one of
  those that listen on `0.0.0.0` or the virtual address.

The limits:

- **Up to 8 ports for a service, and 256 for all services together**, counted once a replica.
- Each from 1024 to 65535, not 9440..9445 or 30000..39999, and not the service's `port`, one
  of its replicas' ports or its standby's replication port.
- The service needs a `port`: that is what gives it a virtual address.

A deploy that breaks one is refused. The ports are part of the deploy, like `egress`: deploy
without the field to take them away. `lexctl rollback` keeps the ones the service has now.
In a deploy request the field is `extraPorts`.

For each extra port LexPlex takes a node port from 39000..39999 (one a replica), where the
listener really is. No team program reaches it by that number, and no other service may name
it for a port of its own.

## 3. Who may connect to a service

These are rules on the VIP. A refused `connect` returns `EACCES`.

**Without `allow_from`**, the owner's team and the system (the operator's services included)
may connect. `visibility` can add
teams, and each added team also needs central IT's consent in its grant:

```yaml
# lex.yaml of team payments
team: payments
services:
  - service: authorizer
    binary: ./authorizer
    port: 8080
    visibility: [checkout]
```

```yaml
# TeamGrant of team checkout
allowed_cross_team_egress: ["authorizer.payments.lex"]    # or "*.payments.lex"
```

The default is `visibility: private`. `public` has an effect only for the operator's own
services, not for a team's.

**With `allow_from`**, only these may connect: the services named, the service itself, and the
node's own processes that are in no service (the TCP and HTTP ingress of section 6 are among
them). A name without a team is a service of your own team.

```yaml
  - service: ledger-db
    binary: ./ledger
    port: 5432
    allow_from: [authorizer, reporting/exporter]
```

```yaml
# TeamGrant of team reporting, for the exporter to be let in
allowed_cross_team_egress: ["ledger-db.payments.lex"]
```

`allow_from: []` admits only the service itself and those node processes.

Know this before you use it:

- **Another team's service gets in only if its own grant allows it**, as with `visibility`: its
  team's `TeamGrant` must be active and list the target in `allowed_cross_team_egress`. Until
  then it is refused like anyone else, whatever `allow_from` says. Taking the permission back, or
  the grant expiring, shuts it out again, open connections included. This does not apply to an
  operator's service, whose `allow_from` is taken as written.
- `allow_from` takes the place of `visibility`; you do not need both.
- A team cannot name an operator's service in it: a bare name always means your own team.
- A service deployed by an older version, and not since, is in no `allow_from`: deploy it again.

Whatever the rules say, a team program cannot reach the cluster's management ports.

## 4. What a service may connect to (outgoing)

**Until a service has `egress`, it may connect anywhere outside the cluster.** Once it has, every
address outside that no rule names is refused (`EACCES`).

```yaml
  - service: authorizer
    binary: ./authorizer
    port: 8080
    egress:
      - to: [payments-provider]        # a tag from the zone list
        ports: 443
      - to: ["office !blocked-region"] # both conditions must hold
        proto: udp
        ports: 514
```

| Key | Values | If left out |
|---|---|---|
| `to` | A list of terms (next section). The rule covers an address if any one of them holds. Required, not empty. | |
| `proto` | `tcp`, `udp`, `icmp` | `tcp` |
| `ports` | `443` or `"8000-8100"` (1..65535). `icmp` has none. | All ports |

- At most 16 rules for a service.
- `egress: []` means **inside the cluster only**. Leaving `egress` out means no restriction.
- A tag that the zone list does not have is refused at deploy (`unknown tag: ...`).
- With rules, the addresses of the cluster's nodes are refused too, except DNS (port 53) on the
  service's own node. Loopback stays open.
- VIPs are not governed by `egress` but by the target's rules (section 3).
- The rules are checked at TCP `connect`, at UDP `connect` and send, and for ping sockets. A
  service with rules also accepts UDP from outside only from addresses its rules allow.
- A team service can never connect to a node's ingress ports, with or without rules.

A node does not start a service before the rules are in its kernel; if it cannot put them there
within 5 s, the deploy fails.

**Rules are by address.** There is no rule by DNS name or TLS server name.

## 5. Names for outside addresses: the zone list

`egress` and `ingress_from` name addresses by **tag**. The operator gives the tags their
addresses, in one list for the cluster:

```
# zones.txt: <prefix> <tag> [tag ...]
10.20.0.0/16        office
203.0.113.0/24      payments-provider
192.0.2.0/24        blocked-region
2001:db8:10::/48    office
```

```bash
lexctl admin zones apply zones.txt    # replaces the whole list
lexctl admin zones                    # shows the one in use
```

A **term** is:

- one or more tags, separated by spaces, all of which must apply (`office`,
  `office !blocked-region`); `!tag` means the address does not have the tag. In YAML, put a term
  that starts with `!` in quotes.
- `any`: every address.
- `unclassified`: an address with no tag at all.

Limits of the list: IPv4 prefixes `/0`..`/32`; IPv6 `/3`..`/64` within `2000::/3`; the bits
after the prefix must be zero; tags are `a-z 0-9 - _`, at most 32 characters; at most 62 tags and
1022 different combinations of them. A bad list is refused and the old one stays. If a new list
drops a tag that a deployed rule uses, that term holds for **no** address. The cluster's own
node addresses are always "inside" and need no tag.

LexPlex does not fetch lists of cloud providers' or countries' addresses. Put the prefixes you
need into the file yourself.

## 6. Traffic from outside (ingress)

Nothing outside the cluster can reach a team service's own port. There are two doors, and each
needs the port in the team's grant:

```yaml
# TeamGrant
allowed_ingress_ports: [8443, 8080]
```

**A plain TCP port on every node** (`ingress_port`). Use this for anything with TLS or another
protocol, or that needs its headers.

```yaml
  - service: web
    binary: ./web
    port: 8443
    ingress_port: 8443
    ingress_from: [office]     # leave out: anyone
```

`lexplex` relays connections on `<node>:8443` to the service's VIP. The service needs `port`.
One service per port, at most 1024 relayed connections per node, and not the ports from
`raft_port` to `raft_port`+9, nor 5140. The service sees the node's address, not the client's.

**The HTTP ingress** (`expose_ingress`), for plain HTTP requests:

```yaml
  - service: api
    binary: ./api
    port: 8080
    expose_ingress: true
```

```bash
curl http://<node>:9443/ingress/payments/api/health
```

The port is `http_port`+1 (9443 by default). It is a simple proxy:

- It forwards the method, the path and the body. **The client's headers are dropped**, cookies
  and `Authorization` included. A request body needs `Content-Length` (at most 2 MiB); a chunked
  request body is not read.
- One request for each client connection.
- The reply is passed on as it arrives, whatever its length. It should say where it ends, with
  `Content-Length` or chunked encoding; otherwise the service has to close the connection.
- A service has 1.5 s to start answering (502 otherwise), and may not pause for more than 10 s
  within a reply.
- A request is sent a second time only if its method is safe to repeat (`GET`, `HEAD`, `PUT`,
  `DELETE`, `OPTIONS`, `TRACE`) and nothing of a reply has reached the client. A `POST` or `PATCH`
  that gets no reply is answered 502.
- No TLS.

**`ingress_from`** limits who may use either door, by zone terms. On `ingress_port` the kernel
drops the connection attempt of anyone else; the HTTP ingress answers 403. It does not replace
`allow_from`, which is about services inside.

There is no UDP or QUIC ingress.

## 7. Outside UDP

A service's datagram socket accepts a datagram from outside the cluster only if it is connected
to the sender, or has sent to that address and port in the last 180 seconds. It remembers the
last 170 destinations. This holds with or without a zone list, for IPv4 and IPv6. Replies to DNS
queries and other requests arrive as before, and UDP between services through VIPs is not
affected.

So **a UDP server that must be reached first from outside cannot be run as a service.**

## 8. When rules change

When the VIP table, `allow_from`, `egress` or `ingress_from` changes, each node looks over its
established TCP connections and **ends those that a new `connect` would now be refused**. Both
ends get a reset, and later calls report `ECONNRESET`. Not ended:

- a connection whose replica only left the table, or whose service was deployed again elsewhere;
- the node's own connections, except a client on an ingress port that `ingress_from` no longer
  allows.

UDP is checked for every datagram, so it follows the new rules at once.

## 9. Encryption between nodes

On by default, between nodes that can do it: **every IPv4 TCP and UDP packet between them** is
sealed with AES-256-GCM, by a process `lexplex mesh`. Keys come from a hybrid post-quantum
handshake (port 9444) and are changed every hour (`mesh_rekey_ms=3600000` in `lexplex.conf`).

```bash
lexctl admin nodes             # shows each node's state
lexctl admin mesh off 3        # turn it off for node 3, for example before a downgrade
lexctl admin mesh on 3
```

**Not sealed this way:**

| Traffic | Protection it has |
|---|---|
| Raft, port 9440 | Encrypted by Raft itself |
| Gossip, port 9441 | Signed, **not encrypted** |
| API, port 9442 | Requests are signed, **not encrypted**: service specifications and logs cross it readable |
| HTTP ingress, port 9443 | None |
| ARP, ICMP, IPv6 | None |
| Anything to or from outside the cluster | What the application does itself |

- A sealed UDP datagram may be at most 1416 bytes (`EMSGSIZE` beyond).
- If the sealing process dies, traffic between nodes stops until it is back. It is never sent in
  the clear instead. UDP can be lost in such a gap, and while a cluster is forming.
- Moving the ports: a `gossip_port` or `http_port` outside 9440..9444 is sealed like other
  traffic, and a restart of the sealing process can then start a failover. Keep the defaults.

## 10. Link speed and caps

`link_mbit` in a node's `lexplex.conf` and `cap_mbit` on a service limit what a node or a
service sends. How they work, and how teams share the link, is in
**[Team Shares, section 6](team-shares.md#6-network)**.

## 11. Cross-node routing and `LexWire`

A connection to a VIP is looked up in a routing table in the kernel (up to 1,024 entries, one for
each replica of a service's `port` and of each of its `extra_ports`). If the
chosen replica is on another node, the packets carry a 16-byte **`LexWire`** header, and the
TCP segment size is held to 1360 bytes so that they fit cloud overlay networks without
fragmentation. A connection to `node:port`, or to an address outside, has no such header.

| Header field | What it is for |
|---|---|
| **Class** (and IP `TOS 0xB8` for urgent) | The connection is handled in the class of the service it goes to, on the other node too. The receiving node takes the class from its own table, not from the packet. |
| **Service and generation** | A packet meant for a service that has since been replaced or removed is refused, so a port that was used again gets nothing that was not meant for it. The connection fails with a reset and the client connects again. |
| **Source** | Lets the receiving node check `allow_from` again, in case the sender's table is older. |

## 12. Upgrades and older nodes

- Moving from a kernel without these features **needs a reboot**. A live upgrade is refused,
  and LexPlex reports it. Reboot the nodes one at a time.
- **Rules need every node upgraded.** A deploy or a rollback of a service with `allow_from`,
  `egress` or `ingress_from` is refused while any node runs an older LexPlex or kernel, and the
  error names the node. All nodes count, because callers and HTTP ingress are on any of them.
  A node that is down is not asked, unless the service would run on it. Services without rules
  deploy and run as usual, so a rolling upgrade goes on.
- **What older software does on its own cannot be changed by the newer nodes:**
  - An older leader drops the rules from a deploy or a rollback and says nothing. The new
    `lexctl` asks the leader before a deploy and refuses. A rollback and your own API client do
    not ask, and an older `lexctl` does not send the rules at all. After the upgrade, deploy
    such services again.
  - An older node added to a cluster, or put back on one, while services have rules does not
    enforce them for what it does itself. Upgraded nodes refuse its TCP calls to a service that
    has `allow_from`. Its UDP to such a service gets through, and its HTTP ingress lets in
    clients that `ingress_from` keeps out. **Do not add or downgrade a node to an older version
    while services have rules.**
- A LexPlex on an older kernel is not a supported pair. It answers that it cannot enforce
  rules, and does not start a service that has them.
- **`extra_ports` needs every node** to have a LexPlex and a kernel that know them, since a
  caller may be on any node. A deploy is refused otherwise, naming the node; also when a node
  that is up, or one the service would run on, does not answer. `lexctl` refuses too if the
  leader is older, since it would drop the field. A node with an older kernel does not start
  such a service. An older leader drops the field from a rollback or from a request of your
  own, as it does rules. Upgrading from a kernel with network rules to one with `extra_ports`
  needs no reboot.
- A service deployed before the upgrade has no identity of its own in the rules until it is
  deployed again (see section 3).
- A node that cannot seal stays as before, and so does traffic with it. Once a node has sealing
  on, an older version installed on it gets no service traffic: run
  `lexctl admin mesh off <node>` first.

## 13. Trying it on your machine

**A three-node cluster in virtual machines.** It needs KVM, not root.

```bash
lexell/kernel-poc/scripts/lexplex-dev start
lexell/kernel-poc/scripts/lexplex-dev demo                 # deploys a small example
lexell/kernel-poc/scripts/lexplex-dev ctl admin zones apply zones.txt
lexell/kernel-poc/scripts/lexplex-dev ctl up -f lex.yaml
lexell/kernel-poc/scripts/lexplex-dev stop
```

Its team is `dev`, which may use ingress ports 80, 5432, 8080 and 8443. Your machine appears to
the cluster as `10.42.0.1`, so a zone line `10.42.0.1/32 host` and `ingress_from: [host]` let in
exactly you.

**The simulator** runs the rule, share and pacing code with simulated nodes, clock and links. It
needs neither a virtual machine nor root:

```bash
python3 lexell/kernel-poc/tests/test_lexnet_sim.py
python3 lexell/kernel-poc/tests/test_lexnet_sim.py --seed 7 --case <name> --trace
```

**Tests in virtual machines:** `test_lexnet_policy.py`, `test_lexnet_recheck.py`,
`test_lexnet_mesh.py`, `test_lexplex_dev.py` and `test_lexplex_3node.py` in
`lexell/kernel-poc/tests/`.

## 14. Not built, and limits

- Rules are about addresses, ports and protocols (layer 4). No rules by DNS name, TLS name or
  HTTP path, and no L7 routing or rewriting. If you need that, run an HTTP router as a service.
- No fetching of cloud providers' or countries' address lists.
- No UDP or QUIC ingress. No outside-first UDP server as a service.
- All replicas of a service run on one node, so they add no resilience to losing that node.
- Ordinary services do not move to another node when theirs fails; they start again when it
  does. Only a service deployed with a lease and a standby (`partitionPolicy` and `standbyNode`
  in a deploy request; `lex.yaml` has no field for them) fails over.
- Encryption covers traffic between nodes only, with the exceptions in section 9.
- Speed limits and shares govern what a node sends, never what it receives.

---

*Next: [Embedded Raft Control Plane, Dynamic 3..16 Scaling & Zero-Trust Security →](control-plane-and-security.md)*
