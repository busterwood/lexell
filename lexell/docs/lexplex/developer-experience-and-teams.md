# Developer Experience, `lexctl` & Multi-Team Enclaves

*[← Back to LexPlex Overview](../../../LEXPLEX.md) · [LexKernel Overview](../../../LEXKERNEL.md)*

Most cloud platforms force application teams to become part-time infrastructure engineers — maintaining Dockerfiles, multi-hundred-megabyte base images, Helm charts, `NetworkPolicy` YAML, Vault sidecars, and separate `kubectl`/`docker`/`helm` toolchains just to deploy a Go API talking to PostgreSQL.

**LexPlex** gives Central IT hard, kernel-enforced boundaries and gives product teams a **3-command workflow (`lexctl`)** that ships unmodified Go, Node.js, PostgreSQL, Python, or native Lexell services in milliseconds — with **zero Dockerfiles, zero sidecars, and zero `iptables` rules**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-devflow-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-devflow-light.svg">
  <img alt="Developer Experience flowchart from local Linux/macOS build across 3 adoption rungs through lexctl up SHA-384 delta push to live 4 ms deploys and team-scoped operations" src="../charts/lexkernel-plex-devflow-light.svg">
</picture>

---

## 1. Central IT Grants a Team Enclave (`TeamGrant`)

Central IT owns the physical servers, Ring-0 kernel rollouts, and cluster capacity — without bottlenecking every application deployment. Once per team, an operator generates a post-quantum team keypair and signs a **`TeamGrant`** YAML with `operator_root` (`HYBRID_DSA87`):

```yaml
# payments-grant.yaml
team: payments
team_id: 1
pub_key_file: ./keys/payments.pub
max_memory: 384M
max_replicas: 8
max_tasks: 32
max_qos: latency-sla           # Teams can never claim critical kernel QoS (0)
uid_base: 20000                # Deterministic non-root UIDs 20000..20999
allowed_ingress_ports: [8080]
share: 100                     # Optional: the team's weight on a busy network link (1..10000)
urgent_pct: 25                 # Optional: how much of the link its urgent data may take first
```

```bash
# Generate a post-quantum team keypair (HYBRID_DSA87 default, or --profile cnsa2-strict)
lexctl admin keygen --team payments --out ./keys

# Sign and commit the TeamGrant into Raft in one command
lexctl admin grant issue -f payments-grant.yaml
```

From that moment on, the `payments` team deploys autonomously within its cryptographically enforced quota, QoS ceiling, and UID range — and Central IT can revoke a compromised team key cluster-wide in one Raft commit (`lexctl admin grant revoke payments`).

---

## 2. App Developers Ship in 3 Commands (`lex.yaml` + `lexctl`)

Application teams never touch Dockerfiles, container registries, or cluster firewall rules. They describe their services in a plain `lex.yaml` file and ship with `lexctl`:

```yaml
# lex.yaml (team: payments)
team: payments
services:
  - service: ledger-db
    rootfs: ./rootfs/postgres-18
    entry: /bin/app
    port: 5432
    qos: latency-sla
    memory: 128M
    visibility: private        # Only payments services can connect

  - service: authorizer
    rootfs: ./rootfs/go-authorizer
    entry: /bin/app
    port: 8080
    qos: latency-sla
    memory: 128M
    visibility: [checkout]     # Explicitly exposed to the checkout team
```

```bash
# 1. (Optional) Unpack any standard Linux OCI container tarball into a LexCAS rootfs
lexctl import oci ./postgres-18.tar -o ./rootfs/postgres-18

# 2. Store AES-256-GCM encrypted team secrets (mounted 0400 at /run/team-secrets/)
lexctl secret set LEDGER_TOKEN pay-secret-9981

# 3. Deploy: chunks locally (64 KiB SHA-384), uploads only missing delta blocks, rolls out
lexctl up -f lex.yaml
```

### Everyday Team Operations (Strictly Scoped to Your Team)

Every `lexctl` command authenticates with the team's `HYBRID_DSA87` key (or a fast 5-minute `HMAC-SHA-384` `POST /auth/session` token) and sees **only** that team's services, logs, secrets, and quota:

```bash
lexctl status                          # Team services, assigned VIPs & health
lexctl top                             # Live TUI: WLM P50/P99 latency, replicas & quota
lexctl logs authorizer -f              # Stream 256 KiB per-service stdout/stderr ring
lexctl exec authorizer -- /bin/sh      # Run a command inside the service's ServiceCtx
lexctl quota                           # Current RAM, replica & cert expiry headroom
lexctl rollback authorizer             # Instant revert to previous LexCAS manifest
lexctl remove authorizer               # Stop it and delete it, on every node
```

### What keeps running

A deployed service is kept running until you remove it.

- **A node that restarts** starts its services again, without a new deploy. So does a node that
  was off when a deploy named it.
- **A process that exits with status 0** is finished and is not started again. Any other end is a
  crash: it is started again after 100 ms, doubling to 30 s, and from 100 ms again once it has run
  for 60 s. `lexctl logs <service>` says how each process ended.
- **A replica that is down** gets no new connections until its port listens again (or 5 s after it
  started, if it never listens on TCP).
- **Not restarted: a primary with a lease** (`partitionPolicy` 1), whose standby may have taken
  over. A standby is restarted as a standby. Deploy the service again to replace a lost primary.
- **A service that was stopped** through the node's `/containers/stop` or `/shutdown` stays
  stopped until it is deployed again.
- **`lexctl rollback <service>`** takes the previous image and leaves the rest as deployed: port,
  replicas, arguments, limits, and the team, also when the operator does it. A service with a lease
  or a standby is two deploys, and is refused with `NO_ROLLBACK_WITH_A_STANDBY`: deploy the
  previous image for both roles instead.
- **`lexctl remove <service>`** works for your own team's services only. It deletes the route, the
  DNS name, the network rules, the leases and the placements. If the node that ran it is off, it is
  not started when the node returns; the command lists such nodes in `nodesNotReached`.
- Services deployed before this behaviour existed are restarted only after their next deploy.
- **A node's port belongs to one team.** A deploy is refused with `PORT_TAKEN` if it would take a
  port that another team's service has on that node (a replica's port or a standby's replication
  port), another team's ingress port, or an ingress port that is another team's service port. The
  operator's services count as another team, in both directions. Your own team's deploy on the same
  port replaces your service, as before.

### Priority classes

A service runs in one of four classes: `critical` (the system's), `latency-sla` (urgent),
`interactive` or `batch`. `qos:` in `lex.yaml` names it.

- **A service that names no class is `interactive`**, a team's and the operator's alike. If the
  team's grant allows no higher than `batch`, it is `batch`. Before, a team's service got the
  highest class that its grant allowed: **such a service becomes interactive at its next
  deploy**. Name `qos: latency-sla` to keep it urgent. An operator's service that was deployed
  without a class stays as it was until it is deployed again.
- **The class deployed is a ceiling.** A program may lower its class and come back up to it,
  never above: not with `setpriority` or `ioprio_set` (which succeed where they would on Linux,
  and give at most the ceiling), not with `lexkernel`'s `setEnclave` or a native-ring request,
  and not in a child, a thread, a program it `exec`s or one that `lexctl exec` starts in the
  service. `getpriority` and `ioprio_get` still answer what was asked for. A service deployed
  `latency-sla` returns to it with `setEnclave(lk.QoS.LatencySla, ...)`; `setpriority` with a
  negative nice and `IOPRIO_CLASS_RT` are refused to a team's program, as before.
- **Urgent traffic** raises the receiver only if it belongs to no service. A service has its own
  class already.
- **A team is never `critical`.** A grant with `max_qos: critical` counts as `latency-sla`, as
  does an operator's `qos: critical`.
- A service reaches no other service's priority, as it reaches none of its signals.

`/proc/<pid>/enclave` shows the class (`qos`) and, in a service, the ceiling (`ceiling`).

### The network link

When teams have more to send than a node's network card takes, the card is shared by team,
not by connection: a team with a hundred connections gets no more than a team with one.

- **`share`** (1..10000, 100 if the grant does not say) is the team's weight. Of two teams
  that both wait, one with `share: 300` sends three times as much as one with 100. The
  operator's services and the system (the cluster's own traffic among it) count as one team
  with weight 400.
- **`urgent_pct`** (0..100, 25 if the grant does not say) is the part of the link's recent
  bytes, plus 64 KiB, that the team's urgent data (`latency-sla`) may take ahead of other
  teams. Beyond it, the data is sent like the team's interactive data, out of the team's own
  share: calling everything urgent gets a team nothing more. It is the same setting as
  `sla_disk_pct`; name one of them.
- Within a team the classes are weighted as the scheduler weighs them: `latency-sla` 4 times
  `interactive`, `interactive` 8 times `batch`. A connection's class is that of the service
  it goes to; a program that is `batch` stays `batch`.
- A datagram cannot wait. One of a team that is ahead of its share while others wait is
  refused, as when the card's queue is full (`EIO`).
- **A share is not a speed limit.** A team that is alone gets the whole link, and one that was
  silent has saved nothing. The two speed limits are the settings below.
- **The share is of what each node sends.** It is not a share of what a node receives: other
  nodes' senders are not slowed for it. It is also no share of a queue outside the node: what
  is already on its way, at the switch or at the receiver, is served as it comes, and one
  connection still sends no more than its window in each round trip.
- A node older than this refuses a grant that names `share` (`TEAM_GRANT_SIG_INVALID`).
  Grants without it are as before.

### A slower network behind the card, and speed limits

Shares decide who goes next where the node's own network card is the slowest place on the
way. If the switch or the provider's limit is slower, the queue forms there, where nobody
knows teams or classes. Two optional settings keep the traffic within a speed. **Both limit
what a node sends, not what it receives.**

- **`link_mbit`**, a line in the node's `lexplex.conf`: what the node may send, in Mbit/s
  (1..1000000).

  ```
  link_mbit=940
  ```

  Set it **a little below the real speed**, some 5 %: only then does the queue form in the
  node, where shares and priorities hold, and not behind it. With it, shares also hold
  between sealed and unsealed traffic. It takes effect when `lexplex` starts.
- **`cap_mbit`**, a field of a service in `lex.yaml` (`capMbit` in a deploy request): what
  the service may send from each node, in Mbit/s (1..1000000). All its replicas on one node
  share it.

  ```yaml
    - service: exporter
      rootfs: ./rootfs/exporter
      entry: /bin/app
      cap_mbit: 200
  ```

  Deploy the service again to change the cap, or without the field to remove it.
  `lexctl rollback` keeps it. A node takes caps for at most 128 services, and a deploy of one
  more is refused.
- A cap gives no right to a share, and a capped service holds up no other.
- Counted is what goes on the wire: headers, sealing and Ethernet's framing included, and
  also retransmissions and acknowledgements, which are never held back. A program sees some
  4 % less than the setting as its data.
- A datagram ahead of its time is refused, as when the card's queue is full (`EIO`). The node's
  link speed never refuses the operator's and the system's datagrams, or a team's urgent ones
  within its allowance. A team's flood of datagrams takes the team's share, and may leave the
  same team's own connections very little of it.
- Traffic within a node (loopback) is neither limited nor counted. So are ARP, ping answers
  and the few frames of LexWire's own handshake.
- A cap is on what the service's own sockets send. What a client outside gets through an
  ingress port or the HTTP ingress is sent by `lexplex`, which the cap does not limit.
- **Older nodes** ignore both settings. A node whose kernel is older than its `lexplex` says so
  in its log and runs without them. After such a kernel has been upgraded while it runs, restart
  `lexplex` on the node, which gives the kernel its link speed only when it starts. While the
  leader is older, a deploy drops `cap_mbit`: deploy the service again after the upgrade.

### A team's users

A team's programs run as `uid_base + 1` to `uid_base + 999`. A new grant is refused if that
thousand is not within 1000..65535 (`uid_base` 1000 to 64536) or meets another team's: two
teams with one user would reach each other's files and processes. A revoked team keeps its
users, since its files remain, unless the new team takes over its `team_id`. Renewing a grant
with the `uid_base` the team has is not refused for another team's sake. Grants already stored
stay as they are. `lexctl`'s default, `20000 + (team_id - 1) * 1000`, is too high from
`team_id` 46 on, so name a `uid_base` for those teams.

### What a program starts with

- Descriptor 0 is `/dev/null`, 1 and 2 are the service's log, and nothing else is open. This
  holds after a restart and for `lexctl exec`.
- A core has 16 pipes, and each service's log takes one. When none is left, a new service
  writes its output to the node's console, has no log, and `lexctl exec` fails with
  `pipe failed`.
- **The console is the operator's.** A team's program cannot open `/dev/console` (`EACCES`)
  or `/dev/tty` (`ENXIO`): through both it would read what an operator types.
- A service deployed with `binary:` runs in the node's root file system, as its own user. The
  cluster's database (`db_dir`) is root only. In the image store (`/mnt/var/lexcas`) it can
  reach its own executable and lists nothing, and a team service's root file system is open to
  that service's group only. Other files of the node that are readable to all it can read:
  use a root file system (`rootfs:`) for a team's service. An operator's root file system is
  open as before, so a team that has the very same image, and so knows its name, could read
  what an operator's service writes there for all to read.
- `lexctl exec` exits with the program's status, 128 plus the signal if one ended it, and 1
  with the reason on stderr if the program could not be started.

---

## 3. Fail-Closed Multi-Team Isolation in Ring 0

Suppose the **`checkout`** team deploys a Node.js v26 web service (`checkout-web.checkout.lex`) onto the exact same cluster as **`payments`**:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-teams-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-teams-light.svg">
  <img alt="Multi-team enclaves showing Central IT signed TeamGrants, payments team running Go authorizer and private PostgreSQL ledger-db, checkout team running Node.js allowed to authorizer and blocked in Ring 0 with -EACCES from ledger-db, with 444 KiB SHARE_RO RAM sharing" src="../charts/lexkernel-plex-teams-light.svg">
</picture>

- **Automatic team-scoped DNS:** Every container receives `search <team>.lex svc.lex` in `/etc/resolv.conf`. Inside `payments`, `connect("ledger-db:5432")` resolves `ledger-db.payments.lex` automatically without colliding with another team's `ledger-db`.
- **O(1) fail-closed Ring-0 VIP bitmask (`0` locks, `0` `iptables`):**
  - `authorizer.payments.lex` declared `visibility: [checkout]` **and** `checkout`'s `TeamGrant` allows `authorizer.payments.lex` → Ring 0 sets bit `2` in `VipRouteEntry.allowedTeamsMask` → `checkout-web` gets **`200 OK`**.
  - `ledger-db.payments.lex` is `visibility: private` → bit `2` is clear → `checkout-web` calling `connect("ledger-db.payments.lex:5432")` fails immediately inside Ring 0 with **`-EACCES` (`errno = 13`)**.
  - Any tenant attempting raw non-VIP east-west traffic to the nodes' own ports (`9440..9445`) or to a node's underlay ports (`30000..39999`) is likewise blocked in Ring 0 with **`-EACCES`**. The second range is closed only towards cluster nodes, the node itself and loopback (and the local subnet while the node list is not known): a server outside the cluster may be called on any such port.
- **Shared RAM, isolated secrets:** Both teams still share read-only `glibc`, Go, PostgreSQL, and Node.js pages in physical RAM via `LexCAS SHARE_RO` (**`444 KiB`** incremental RAM per extra container across teams), while `/run/team-secrets/` is decrypted only for the owning team (`mode 0400`, `uid = uidBase + svcIdx`).
- **Audited policy rejections:** Any team attempting `qos: critical`, exceeding `max_memory`, reading another team's logs/secrets, or deploying into another team's namespace is rejected with **`403 Forbidden`** and emits a structured RFC 5424 `AUTH_REJECT` Syslog alert.

---

## 4. Three Progressive Developer Rungs (`Linux` → `lexrun` → `import "lexkernel"`)

Developers adopt LexKernel capabilities at their own pace — without breaking local Linux or macOS development:

1. **Rung 1 — Unmodified Linux binaries (zero code changes):** Ship standard Go, PostgreSQL, Node.js, Python, or C/C++ binaries straight via `lexctl up` or `lexctl import oci`.
2. **Rung 2 — Zero-code WLM & sandbox opt-in (`lexrun`):** Wrap any existing binary with `lexrun` to attach an SLA enclave, memory limit, and dropped kernel capabilities without editing its source:
   ```bash
   lexrun --qos latency-sla --deadline-us 5000 --mem 512M --drop-caps -- /usr/bin/node app.js
   ```
3. **Rung 3 — Native Lexell SDK (`import "lexkernel"` with automatic POSIX fallback):** Write latency-critical services in Lexell using `lexell/lib/lexkernel.lxl`. On LexKernel (detected via `/proc/lexkernel`), calls invoke native `LexRing`, WLM enclaves, `SHARE_RO` page grants, and `LexLink` channels directly; on Linux/macOS laptops, the exact same code falls back transparently to standard POSIX I/O:
   ```lxl
   import "lexkernel" as lk

   fn main(): int {
       try lk.setEnclave(lk.QoS.LatencySla, u32(5000))
       try lk.dropCaps(u64(0))
       var ring = try lk.openRing(u32(0))
       let page = try ring.readVerifiedBlock(diskFd, lba4k, expectedCrc32c, u16(0))
       ...
   }
   ```

---

## 5. Verified Live Telemetry (Gates 62a & 62b)

Every commit verifies the full multi-team developer workflow end-to-end inside a **live 3-VM KVM `LexPlex` cluster** driven directly by `/bin/lexctl` and `/bin/lexrun`:

- **Polyglot multi-team stack via `lexctl up`:** Central IT issues `HYBRID_DSA87`-signed `TeamGrant`s for `payments` and `checkout`; `payments` deploys **PostgreSQL 18.7** (`81.5 MB` deduplicated, `69/1666` delta chunks) + **Go 1.27** `authorizer`; `checkout` deploys **Node.js `v26.14.0`** (`159.8 MB` deduplicated, `5/2448` delta chunks).
- **Live Ring-0 enforcement:** `checkout-web` (Node.js) queries `authorizer.payments.lex:8080` → Go queries `ledger-db.payments.lex:5432` PostgreSQL and returns live rows (`200 OK`), while direct `connect()` from Node.js to `ledger-db.payments.lex:5432` returns **`EACCES`** immediately in Ring 0 (`secret_isolated: true`).
- **CLI & cross-team RAM sharing:** Verified `lexctl status`, `top --once`, `quota`, `logs`, `exec authorizer -- /bin/app --whoami`, `admin nodes`, `403` + RFC 5424 `AUTH_REJECT` on `qos: critical` / over-quota / cross-team log & deploy probes, **`444 KiB`/extra container** cross-team `SHARE_RO` RAM (`7,941` pinned RO pages), **`0` leaked physical frames**, and `e2fsck -fn` clean on all 3 nodes.

```bash
# Run LexKernel SDK POSIX-fallback & memory-leak test (LXL_CHECK=1)
LXL_CHECK=1 LXL_LIB=$PWD/lexell/lib lexell/compiler/out/lxlc lexell/tests/lexkernel_sdk_test.lxl -O --run

# Run all 12 live multi-VM LexPlex cluster gates (including Gates 61, 62a & 62b)
python3 lexell/kernel-poc/tests/test_lexplex_3node.py
```

*Next: [Embedded Raft Control Plane & Mandatory Post-Quantum Security →](control-plane-and-security.md)*
