# Millisecond Hot-Standby Failover, Safety Leases & Network Split Policies

*[← Back to LexPlex Overview](../../../LEXPLEX.md) · [LexKernel Overview](../../../LEXKERNEL.md)*

When a node crashes or an East-West switch drops packets, conventional cluster orchestrators apply a single blunt pod-eviction timeout (`10–45 s`) to every workload. That creates two opposite failure modes:
1. **Unnecessary outages for stateless apps:** Healthy web frontends on an isolated rack get killed just because they lost contact with the control plane.
2. **Split-brain corruption or long outages for stateful apps:** Promoting a new primary too early lets two nodes accept conflicting writes; waiting 30+ seconds for conservative timeouts causes a visible customer outage and still requires a cold process start.

LexPlex solves both by requiring an explicit **`PartitionPolicy`** per service and pairing Raft-fenced 250 ms leases with pre-warmed hot standbys.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-failover-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-failover-light.svg">
  <img alt="Zero-split-brain failover timeline after hard-killing Server 1: 250 ms lease + 20 ms guard band followed by 2-4 ms in-memory promotion on Server 2 with 0 lost commits" src="../charts/lexkernel-plex-failover-light.svg">
</picture>

---

## 1. Per-Service Partition Policies (`Survive` vs. `FenceOnLeaseExpiry`)

Every deployed service declares how it behaves if its host loses Raft quorum contact:

| Policy | Intended Workloads | Behavior During Network Split or Node Loss |
|---|---|---|
| **`PartitionPolicy.Survive`** | Stateless HTTP frontends, APIs, read-only caches, compute workers | **Stay up and keep serving.** Local `LexIngress` and surviving local callers continue routing to the container; no healthy stateless process is killed over a control-plane blip. |
| **`PartitionPolicy.FenceOnLeaseExpiry`** | Primary databases, financial ledgers, sequence/lock coordinators | **Strict single-writer safety.** The active primary holds a `250 ms` Raft-renewed lease (`50 ms` heartbeat) and self-fences *before* expiry if isolated, allowing the quorum side to promote a hot standby with **zero split-brain**. |

---

## 2. How `2–4 ms` Zero-Split-Brain Promotion Works

For `FenceOnLeaseExpiry` workloads, LexPlex eliminates both split-brain and cold-boot recovery time:

1. **Synchronous hot-standby mirroring:** While Primary (Generation `g`) runs on Node 1, every state mutation is mirrored synchronously over TCP/LexWire to a pre-spawned hot standby already resident in memory on Node 2 before acknowledging `OK` to the client.
2. **Monotonic clock lease math (`250 ms + 20 ms` guard band):** Using drift-free monotonic hardware clocks (`pvclock` on KVM / invariant `TSC` + SNTP discipline on bare metal), the primary immediately stops accepting writes and fences itself if it cannot renew its lease within `250 ms`. The surviving Raft quorum waits out the exact remaining lease window plus a **`20 ms` clock-skew guard band** (`~270 ms` worst-case bound from an unannounced power cut).
3. **In-memory promotion & `generation` bump (`2–4 ms`):** Once the lease guard band elapses, Raft atomically increments the service placement to `generation = g + 1`, promotes Node 2's warm standby in **`2–4 ms`**, updates per-core `VipRoutePage` entries across the cluster, and broadcasts Gratuitous ARP (`GARP`) for external North-South VIPs.
4. **Hardware-fast stale-packet rejection:** Even if a zombie packet from Generation `g` were delayed in a switch buffer, its 16-byte `LexWire` header carries `gen = g`, causing receiving kernels to drop it immediately with `LEXWIRE_STALE_ROUTE`.

### A primary that stops itself

A primary that cannot renew its lease stops itself. Its server may still be heard by the
others, so they see no reason to promote. Once the primary's process has ended, its server
sends the leader `POST /lease/stopped`, sealed like other node calls, and repeats it until
the catalog shows the failover. The message names the deploy that started the instance and
the lease generation, so the leader ignores an old or repeated one. The leader promotes the
standby if it has heard from the standby's server in the last 120 ms.

If the standby cannot take over, the service stays down and the primary is not started
again. After 2 s the leader prints `ALERT <service> is DOWN`, sends the syslog event
`SERVICE_DOWN_NO_STANDBY`, and lists the service under `downNoStandby` in `/status`, which
`lexctl status` shows. The primary's server prints it too. The standby is made primary as
soon as it answers. To give up on it, deploy the service again.

During a rolling upgrade: a leader from before has no `/lease/stopped`, so the service
stays down as it did before, until a newer node leads.

This covers a primary that stopped itself. One that crashes while its server stays up is
not replaced.

Gate 68 stalls a primary, takes its standby away, and cuts a primary off (three nodes,
QEMU: virtual-only).

### After a failover

The failover is written to the cluster's catalog, so it survives restarts:

- If the promoted node restarts, its instance is started as a standby and made primary
  again with the same `/promote` request and generation. It counts as down until it has
  answered `PROMOTE_OK`. A service that keeps its state only in memory comes back empty.
- The old primary is not started again, and no restarted node fails the service over a
  second time.
- To get a pair again, deploy the primary again. The instance that had taken over is
  restarted as a standby, and the deploy gets a generation above the failover's, whatever
  it names. Deploying only the standby replaces the instance that had taken over, and the
  service has no primary until the primary is deployed too.

---

## 3. Build-Time Determinism Checking (`lxlc --deterministic`)

When building custom replicated state-machine actors in [Lexell](../../../README.md) (where primary and standby stay byte-for-byte synchronized by replaying identical deterministic inputs), subtle bugs like reading wall-clock time or unseeded randomness can cause state drift.

Compiling a service with **`lxlc --deterministic`** rejects nondeterministic constructs at compile time — banning direct wall-clock syscalls, unseeded RNGs, raw threads, and ambient host state while verifying deterministic fixed-point compilation (`seed_check.py`).

---

## 4. Trade-Offs & Boundaries

- **270 ms detection ceiling vs. 2–4 ms promotion:** If a server loses power mid-idle with 250 ms remaining on its lease, quorum waits out the `~270 ms` lease + guard band before taking the **`2–4 ms`** promotion step — trading a quarter-second detection window for mathematical immunity against dual-primary writes without requiring specialized STONITH PDU hardware.
- **No shared read-write POSIX network mounts:** LexPlex deliberately refuses NFS/CephFS shared read-write mounts. Mutable shared state lives in replicated WAL/state streams (such as [LexDB](../../../LEXDB.md) replication) across local NVMe drives.

---

## 5. Verified Live Telemetry (Gate 49)

- **`lxlc --deterministic` verification:** Compiles `det_ledger_actor.lxl` cleanly and rejects all `7` nondeterministic negative test cases at compile time.
- **Partition survival:** Under live L2 network isolation, `PartitionPolicy.Survive` stateless workers continue serving traffic uninterrupted.
- **Hard `kill -9` VM power-cut test:** Mid-transaction across a 3-VM KVM cluster, `test_lexplex_3node.py` abruptly executes `kill -9` on Node 1's entire QEMU hypervisor process. Surviving voters honor the `271 ms` lease guard band, promote Node 2's hot standby (`gen=2`) in **`2–4 ms`**, re-steer `LexIngress`, and complete **`25/25` ledger transactions (`balance 210 → 325`) with `0` lost acknowledged commits**.

```bash
python3 lexell/kernel-poc/tests/test_lexplex_3node.py
```

*Next: [Zero-Reboot Canary OS Rollouts, CLI & Agentless Monitoring →](fleet-upgrades-and-ops.md)*
