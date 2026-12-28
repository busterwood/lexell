# LexWatch

**Hardened zero-agent observability for unmodified Linux ELF binaries and native Lexell workloads — built directly into [LexKernel](LEXKERNEL.md), [LexPlex](LEXPLEX.md), and [LexView](LEXVIEW.md).**

Conventional Linux and Kubernetes observability stacks (Datadog, Sentry, Splunk, Loki, Pyroscope, Alertmanager) impose a heavy licensing, CPU, and memory tax because the OS treats running services as opaque boxes—forcing operators to deploy per-container sidecars, language SDKs, fragile user-space `uprobes`, and log-scraping agents.

Because Lexell controls the syscall boundary ([LexKernel](LEXKERNEL.md)), the identity-aware network fabric (`LexNet`), the process supervisor ([LexPlex](LEXPLEX.md)), and the UI compositor ([LexView](LEXVIEW.md)), **LexWatch** captures APM golden signals, queue-correlated delay attribution, deduplicated crash flight recorders, Bloom-indexed compressed logs, continuous CPU profiles, and dead-man's-switch alerts natively—with **zero hot-path locks, zero Ring-0 allocations, strict `BatchBg` isolation, and zero mandatory guest modification**.

[Architecture](#architecture) · [Footprint & Binary Size](#footprint--binary-size) · [Multi-Resolution History & Baselines](#multi-resolution-history-baselines--gpu-charts) · [Multi-Organisation & Multi-Team Separation](#multi-organisation--multi-team-separation) · [Live Screenshots](#live-screenshots-lexview-webgl2) · [Seven Systems Hardening Decisions](#seven-systems-hardening-decisions) · [What It Replaces](#what-lexwatch-replaces) · [Run the Live Demo](#run-the-live-demo--reproduce-screenshots) · [Verification Suite](#deterministic-verification-suite)

---

## Architecture

LexWatch is inspired by mainframe `SMF` / `FFDC` / `DAE` / `WLM` telemetry and split strictly across two isolated planes:

```mermaid
flowchart LR
    subgraph r0["Ring-0 Kernel Producers (0 LOCK, 0 alloc, 0 blocking)"]
        sysc["syscall / proc / vippub<br/>ProcessExit · CrashSignal · PolicyDeny · VipLeaseFlip"]
        netw["LexNet / netwatch.lxl<br/>L4/L7 Golden Signals · HDR Histograms · M:N-Safe WLM"]
        prof0["Timer Tick (cold.emitProfileTick)<br/>Safe Non-Faulting %rbp Walk (rejects PTE_MMIO)"]
    end

    subgraph rings["Per-Core 25-Page Pinned MAP_SHARED SMF Rings"]
        ctl[("LifecycleControlRing<br/>512 slots · Non-Evicting FIFO")]
        smp[("TelemetrySampleRing<br/>1,024 slots · Loss-Tolerant Overwrite")]
        slab[("NetWatchSlab (32 KiB)<br/>LWN1 Snapshot Export")]
    end

    subgraph bg["User-Space BatchBg Collector (lexwatch.lxl · QOS_BATCH_BG=3)"]
        ffdc["FFDC + DAE Engine<br/>64 KiB FlightRecorder · Smart SymptomHash"]
        logs["Columnar Log Store<br/>zstd (25.9x) + 2 KiB Trigram Bloom"]
        prof2["Tier-2 .eh_frame Unwinder<br/>One-Time Flat PC Table + Flamegraph"]
        edge["OTLP AF_UNIX + /metrics Shim<br/>SLO Webhooks · AES-256-GCM Dead-Man"]
        ui["Live LexView HTTP Triage<br/>/watch/triage · /watch/logs/search · /ffdc/capture"]
    end

    sysc --> ctl
    netw --> smp
    netw --> slab
    prof0 --> smp
    ctl -->|"strict priority"| ffdc
    ctl --> logs
    ctl --> edge
    smp --> prof2
    smp --> ui
    slab --> ui
    ffdc --> ui
    logs --> ui
    prof2 --> ui
    edge --> ui
```

- **Ring-0 producers** (`kernel/telemetry.lxl`, `kernel/netwatch.lxl`, `kernel/cold.lxl`) never allocate heap memory, never acquire blocking locks (`0` `LOCK` or memory-operand `XCHG` instructions verified on every test run via `objdump`), never format strings, never parse DWARF, and never stall on a full ring.
- **User-space `BatchBg` collector daemon** (`user/lexwatch.lxl`) drops immediately to `QOS_BATCH_BG = 3` via `SYS_LEXELL_SET_ENCLAVE`, runs a lock-free single-owner actor loop over `MultiTenantWatchHub` backed by encrypted `/mnt/var/lexwatch/<org>/<team>/` vaults (`.lwchunk` v2 logs with per-tenant keyed trigram Bloom seeds + full header/Bloom AAD, and atomic `.lwts` multi-resolution TSDB reloaded automatically across restarts), authenticates every `/internal/*`, `/watch/*`, and federated peer request with HMAC-SHA256 (`X-LexWatch-Auth` via `0600` `--auth-secret-file`), routes `AF_UNIX` OTLP strictly by kernel `SO_PEERCRED` UID, exposes `/healthz` and `/metrics`, checkpoints gracefully on `SIGTERM`/`SIGINT`, drains `LifecycleControlRing` with strict priority ahead of `TelemetrySampleRing`, emits domain-separated AES-256-GCM dead-man's-switch heartbeats off-actor, and is auto-supervised and PQC-proxied by `LexPlex` (`lexplex.lxl`, `lexplex_runtime.lxl`, `lexplex_services.lxl`, `lexplex_api.lxl`) with continuous supervisor pipe streaming, live Enclave QoS/share sync, and `.eh_frame` registration on service spawn.

---

## Footprint & Binary Size

| Component | LexWatch Addition | Measured Footprint |
|---|---|---|
| **Ring-0 Kernel (`kernel.elf`)** | `+2,320` net LOC (`telemetry.lxl`, `netwatch.lxl`, hooks in `proc`/`cold`/`syscall`) · **`+40.9 KiB`** `.text` · **`+96 B`** in `CoreLocal` (`CoreTelemetry` 72 B + `CoreNetWatch` 24 B; `NetWatchSlab` 31,872 B out-of-band) | `CoreLocal` stays under 20 KiB (`20,296 B <= 20,480 B`); `0` `LOCK`, `0` mem-`xchg`, `0` hot-path allocations |
| **LexPlex Integration (`lexplex`)** | `+1,155` net LOC · **`+33.6 KiB`** `.text` (`lexwatch` supervision, `/watch/*` PQC proxy, tenant/share sync) | Zero extra sidecars per container |
| **Standalone Collector (`lexwatch`)** | `9` Lexell modules (`9,429` code LOC / `10,528` total lines) | **`729 KB`** (`-Os --strip`, `745,600 B`) / **`863 KB`** (`-O`, `883,208 B`); idle host **`VmRSS` `2.1 MB`** (`384 KB` anon heap) |
| **WebGL2 UI (`lexview.wasm`)** | Native GPU ```` ```chart ```` & ```` ```sparkstrip ```` rendering | **`217.1 KiB`** raw / **`82.3 KiB`** gzip (`0` JS charting libraries) |

---

## Multi-Resolution History, Baselines & GPU Charts

Point-in-time counters alone cannot tell an operator whether `p99 = 8.5 ms` or `56% CPU` is normal peak traffic or a post-deploy anomaly. LexWatch pairs a per-tenant encrypted time-series & baseline engine ([lexwatch_tsdb.lxl](lexell/kernel-poc/user/lexwatch_tsdb.lxl)) with native WebGL2 GPU charts and sparklines built directly into [LexView](LEXVIEW.md) ([layout.lxl](lexview/engine/layout.lxl)):

- **Multi-Resolution Rollup Tiers:** Every `(service, metric)` automatically rolls up `10s` raw buckets (`1h`) → `1m` (`24h`) → `15m` (`7d`), selectable live via the `15m | 1h | 6h | 24h | 7d` window switcher.
- **24-Hour Seasonal Baselines ("Normal vs. Unusual"):** Running Welford (`mean ± 2σ`) baselines per hour of day with a spike-dilution guard (`> 1.55×` baseline spikes do not widen the normal envelope) score every signal as `NORMAL`, `ELEVATED (+1.8σ)`, or `UNUSUAL (+3σ / SLA breach)` with exact sigma & multiplier badges.
- **Timeline Event Correlation:** Deploys (`deploy v42`), new crash signatures (`new crash #a84f`), VIP lease flips (`VIP flip`), and live probes project directly onto chart bucket pins so latency jumps line up visually with their root cause.
- **Native GPU Charts & Sparklines:** `LexView`'s freestanding `lexview.wasm` renders ```` ```chart ```` (shaded normal band, dashed SLA line, color-coded bars + caps, vertical event pins) and ```` ```sparkstrip ```` (multi-metric GPU sparklines) directly in WebGL2 quads with **0 JavaScript charting libraries** and sub-millisecond layout.
- **Per-Tenant Encrypted `.lwts` Persistence:** Compressed (`zstd`) and sealed at rest with the tenant's unique SHAKE256 + AES-256-GCM key and AAD (`lwts-v1:<org>/<team>`).

---

## Multi-Organisation & Multi-Team Separation

LexWatch operates both **standalone on `LexKernel`** (for single-node or bare-metal Linux ELF observability) and **deeply integrated with `LexPlex`'s multi-organisation and multi-team security model** (`user/lexwatch_tenant.lxl`, `user/lexplex_conf.lxl`, `user/lexplex_api.lxl`, `cmd/lexctl.lxl`):

| Isolation Boundary | Enforcement Mechanism | Security Guarantee |
|---|---|---|
| **Signed Org & Team Identity** | Hybrid-PQC `TeamGrant` (`Ed25519 + ML-DSA-87`) signs `orgName` and optional `orgAdmin` into `canonicalTeamGrantPayload` (100% backward-compatible with grants omitting them) | Tampering with `orgName`, `orgAdmin`, or using a revoked/expired grant fails cryptographic verification (`principalFromTeamGrant` returns `None`) |
| **Fail-Closed Hierarchical RBAC** | `SCOPE_TEAM` (own `org/team` only) · `SCOPE_ORG_ADMIN` (own `org/*` only) · `SCOPE_OPERATOR` (Central IT cluster-wide) | Cross-org, cross-team, same-team-name-in-other-org (`acme/payments` vs `globex/payments`), and path-traversal probes return **`403 Forbidden` before vault lookup** (zero existence leak) |
| **Physical & Cryptographic Storage Separation** | Dedicated `<baseDir>/<org>/<team>/p_*/chunk_*.lwchunk` v2 files encrypted at rest with **AES-256-GCM** using a unique 32-byte key per `(org, team)` derived via `SHAKE256("LEXWATCH-TENANT-LOGKEY-V1:" \|\| masterKey \|\| org \|\| "/" \|\| team)`, keyed per-tenant trigram Bloom seeds (`SHA256("lwbloom-v2:" \|\| encKey32)`), full 52B header + 2 KiB Bloom bound into GCM AAD, and atomic `.tmp` + `rename` writes | Wrong-org key, wrong-team key, offline Bloom dictionary probing, header/Bloom tampering, cross-tenant file transplant, and plaintext v1 downgrade all fail authentication; **0 plaintext secrets on disk** |
| **Authenticated Control Plane & OTLP Isolation** | Shared `0600` HMAC-SHA256 secret (`X-LexWatch-Auth`) bound to `(scope, org, team, teamId, method, path)` on all `/internal/*`, `/watch/*`, and federated peer calls; kernel `SO_PEERCRED` UID → tenant `[uidBase..uidBase+999]` OTLP routing; instant `/internal/revoke/tenant` enforcement | Localhost processes cannot spoof `X-LexWatch-Scope` headers, forge `/internal/*` control calls, inject OTLP metrics into another tenant's vault, or continue querying after grant revocation |
| **Enclave QoS & Share Visibility** | `LexPlex` pushes each team's `share`, `urgentPct`, `maxQos`, `maxMemPages` and each service's enclave class (`CriticalSys` / `LatencySla` / `Interactive` / `BatchBg`) & coupling (`PackCache` / `SpreadBw` / `IsolateReactor` / `Auto`) to `LexWatch` | Operators immediately see whether every workload is interactive vs. batch, its assigned share weight & %, live consumed share %, urgent disk/net budget usage, memory quota, and `WITHIN SHARE` / `BORROWING` / `NEAR CEILING` / `THROTTLED` status |
| **Noisy-Neighbor Quota Isolation** | Per-tenant `maxChunks` retention quota in `ColumnarLogStore` (`evictOldestIfOverQuota`) | Flooding `acme/checkout` evicts and unlinks **only** `acme/checkout`'s oldest chunks; `acme/payments` and `globex/trading` retain 100% of records |
| **Ring-0 `serviceId` Routing** | `MultiTenantWatchHub.ingestRingEvent` routes every Ring-0 record strictly by `serviceId` to its owning `TenantVault` (unowned kernel events route to operator-only `_system/kernel`) | Zero cross-tenant bleed across interleaved Ring-0 crashes, flows, WLM samples, logs, and SLO alerts |

```bash
# Issue an org-scoped hybrid-PQC TeamGrant (grant.yaml includes org: acme, org_admin: false)
lexctl admin grant issue -f grant.yaml

# Query tenant-scoped observability via LexPlex PQC-authenticated API
lexctl --team payments watch tenants
lexctl --team payments watch triage acme/payments/checkout
lexctl --team payments watch logs ORD-9948123
lexctl --team payments ffdc capture checkout
```

---

## Live Screenshots (`LexView` WebGL2)

All screenshots below are rendered live at **1440×900** by the compiled **`lexview.wasm`** WebGL2 Surface Compositor (`0 ms` layout, zero HTML/DOM layout or JS charting libraries inside the surface) backed directly by a running native **`lexwatch --demo-serve`** process.

> **Transparency note on demo data vs. live workloads:** In `demo_lexwatch.py`, all observability engines (`zstd` + 2 KiB Bloom search, `.eh_frame` parsing on a real compiled `-O2 -fomit-frame-pointer` ELF64 binary, `DaeEngine`, `TsdbStore` rollups/baselines, `SloEvaluator`, AES-256-GCM dead-man's-switch, `MultiTenantWatchHub`, and `lexview.wasm` GPU chart rendering) execute for real, and the latest `checkout` spike point is measured from a real live local HTTP probe (`POST /watch/ingest/...`). The multi-day seasonal history and service catalog (`gateway`, `checkout`, `postgres`, `match-engine`) are deterministic seeded demo fixtures so the full walkthrough runs on a plain Linux host without booting `LexKernel` in QEMU.

### 1. Live Service Topology, GPU Sparklines, Historical Baseline Chart & WLM Delays

Persistent top chrome with Tenant Scope Switcher (`acme / payments`, `acme (Org)`, `globex / trading`, `Central IT`), View Tabs, Time-Window Switcher (`15m | 1h | 6h | 24h | 7d`), GPU Sparkline Strip (`NORMAL` / `ELEVATED` / `UNUSUAL` vs. baseline), primary GPU baseline chart with `deploy v42` / `new crash` / `VIP flip` markers, L4/L7 topology, and M:N-safe `WLM` breakdown:

![LexWatch Live Triage Overview rendered in LexView WebGL2](lexell/docs/lexwatch/img/01-triage-overview.png)

### 2. Enclave QoS Classes, Assigned Shares & Live Consumption

Dedicated **Enclaves** view surfacing every service's LexKernel enclave type (`LatencySla`, `Interactive`, `BatchBg`, `CriticalSys`), cache/reactor coupling (`PackCache`, `SpreadBw`, `IsolateReactor`, `Auto`), **assigned share weight & percentage vs. live consumed share**, urgent NVMe/LexNet SLA budget usage, memory quota, and live scheduler status (`WITHIN SHARE`, `NEAR CEILING`, `THROTTLED`) alongside queue-correlated `WLM` delays:

![LexWatch Enclave QoS and Assigned vs Live Consumed Share Allocation in LexView WebGL2](lexell/docs/lexwatch/img/08-enclave-qos-shares.png)

### 3. Historical Trends, Shaded Normal Baseline Bands & Event Correlation

Dedicated **Trends & Baselines** view rendered natively in WebGL2 quads: multi-signal GPU sparklines against normal envelopes, `checkout` p99 spiking sharply out of its shaded green normal band and across the dashed `SLA 5000us` threshold immediately after `deploy v42` (followed by `new crash #a84f` and `VIP flip`), contrasted directly with `postgres` staying `NORMAL` inside its seasonal baseline:

![LexWatch Historical Trends, Normal Baseline Bands and GPU Sparklines in LexView WebGL2](lexell/docs/lexwatch/img/07-trends-baselines.png)

### 3. Zero-Scrape Columnar Log Search with Per-Chunk 2 KiB Bloom Filters

Querying `10.198.42.207` (embedded inside `peer=10.198.42.207:8080`) across **13,549 log records** packed into **25 time-partitioned `zstd` chunks** (`1.37 MB` raw → `52.8 KB` compressed, **`25.9×` ratio**): **24 of 25 chunks (96%) are skipped in RAM** without calling `zstd.decompress`, returning the exact match with **0% false negatives**:

![LexWatch Bloom-Accelerated Columnar Log Search in LexView WebGL2](lexell/docs/lexwatch/img/02-bloom-log-search.png)

### 4. Hardened Crash Deduplication (`DAE`) & Flight Recorder (`FFDC`)

**1,007 recurring `SIGABRT` crashes** collapsed into **6 full dumps** (`#1, #10, #100, #1,000` + hourly virtual-clock re-sample + manual `lexctl ffdc capture`), with runtime panic wrappers (`abort`, `rust_begin_unwind`, `runtime.gopanic`) stripped from `SymptomHash` and the final pre-exit `stderr` panic line preserved via synchronous EOF pipe draining:

![LexWatch Deduplicated DAE/FFDC Crash Inbox in LexView WebGL2](lexell/docs/lexwatch/img/03-ffdc-crash-inbox.png)

### 5. Tiered Continuous CPU Profiling (Ring-0 `%rbp` + Pre-Parsed `.eh_frame`)

Combines Tier-1 Ring-0 non-faulting `%rbp` walks (zero 8 KiB stack copies) with Tier-2 user-space `.eh_frame` DWARF CFI parsed **once** from a real `-O2 -fomit-frame-pointer` ELF64 binary (`1 CIE, 6 FDEs → 19 flat sorted PC rows`) into O(log N) binary-searchable call stacks:

![LexWatch Tiered Continuous CPU Profile and Folded Flamegraph in LexView WebGL2](lexell/docs/lexwatch/img/04-cpu-flamegraph.png)

### 6. OTLP / Prometheus Edge Shim, Declarative SLO Webhooks & AES-256-GCM Dead-Man's-Switch

Rendered here in LexView's **Nordic** light theme: local `AF_UNIX` OTLP/HTTP ingest (gauge, sum, histogram, spans), local `/metrics` Prometheus scrape (`pg_stat_statements`, quoted `{id}` labels, scientific notation), all 4 declarative SLO webhooks, and the isolated external **AES-256-GCM Dead-Man's-Switch** firing on simulated cluster silence after rejecting 3 spoofed/replayed/stale packets:

![LexWatch OTLP Edge Shim, SLO Webhooks and Dead-Man's-Switch in LexView Nordic Theme](lexell/docs/lexwatch/img/05-slo-deadman-alerts.png)

### 7. Multi-Organisation & Multi-Team Tenant Isolation (`globex / trading`)

Rendered here in LexView's **Obsidian** theme via the live Tenant Scope Switcher: viewing Organisation **`globex`** / Team **`trading`** (`fix-gw -> match-engine:9001`, `match-engine -> risk-db:5432`) in its own AES-256-GCM encrypted vault with zero visibility into Organisation **`acme`**'s services, crashes, or logs:

![LexWatch Multi-Organisation and Multi-Team Isolation in LexView Obsidian Theme](lexell/docs/lexwatch/img/06-multitenant-isolation.png)

---

## Seven Systems Hardening Decisions

| # | Hardening | Failure Mode Prevented | Verified Local Proof |
|---|---|---|---|
| 1 | **Split SMF Rings by Loss Tolerance** | Noisy 99 Hz profiling bursts evicting crash signals, policy denials, or VIP lease flips | `100,000`-sample flood → `98,976` sample drops, **`0` `LifecycleControlRing` drops** across 200 interleaved events (`0 LOCK`/memory-`XCHG`) |
| 2 | **Plaintext Intra-Cluster L7 over Host Tunnels** | Fragile OpenSSL/Go/Node TLS `uprobes` breaking across library upgrades | Opt-in Ring-0 HTTP/1.x (`4xx`/`5xx` + 128-bit W3C `traceparent`) and PostgreSQL v3 (`SQLSTATE`) inspection via `PTE_MMIO`-safe `copyFromUserRamNoAlloc` |
| 3 | **M:N Green-Thread Safe `WLM` Attribution** | Idle Go/Node/Java worker pools parked in `futex`/`epoll_wait` misread as lock contention | Gated strictly by `inflightInbound > 0` (`60/60` idle futex ticks skipped; exact `20 NetDownstream`, `15 NVMe`, `12 CpuQueue`, `8 CpuRun`, `10 Lock` attribution) |
| 4 | **Synchronous Pipe Flush + Smart `SymptomHash` + Exponential `DAE`** | Lost final panic lines on `exit()`, distinct bugs colliding on `abort`/`gopanic`, or permanent silencing of recurring bugs | Synchronous `drainServicePipeToEof` before FD teardown + wrapper-stripped `SymptomHash` + full 64 KiB `FlightRecorder` & 16 KiB stack dumps on `#1, #10, #100, #1000`, hourly, and `lexctl ffdc capture <service>` |
| 5 | **Per-Chunk 2 KiB Full-Record Trigram Bloom Filters** | Elasticsearch inverted-index RAM bloat vs. slow brute-force `zstd` scans across gigabytes of logs | Pure-Lexell RFC 8878 `zstd` (`25.9×` compression) + 16,384-bit (`k=4`) full-record trigram Bloom: **`96%` chunk skip rate**, `0/25` absent decompressed, **`0%` false negatives** on `IP:port`, colon prefixes, partial TraceIDs, and needles past byte 200 |
| 6 | **Tiered Stack Unwinding (No 8 KiB Timer Copies)** | Unwind failures on `-fomit-frame-pointer`/stripped binaries or cache-thrashing 8 KiB stack copies at 99 Hz | Ring-0 `%rbp` fast path sets `REC_F_TRUNCATED` on omitted-FP/MMIO; user-space parses `.eh_frame` **once** into a sorted flat table with `SHT_DYNSYM` and PIE/ASLR `loadBias` support |
| 7 | **OTLP / `/metrics` Edge Shim + Encrypted External Dead-Man's-Switch** | Walled-garden lock-in for domain metrics & shared-fate blindness on total cluster power/ingress failure | Local `AF_UNIX` OTLP/HTTP + `/metrics` scrape into 64-byte binary records + AES-256-GCM heartbeats with fresh 96-bit CSPRNG nonces and `bootEpoch` restart recovery |

---

## What LexWatch Replaces

| Operational Job | Conventional External Stack | LexWatch Native Primitive | Source |
|---|---|---|---|
| Telemetry plumbing & agent | OpenTelemetry Collector, FluentBit, Datadog Agent | Split 25-page pinned `MAP_SHARED` SMF rings + `BatchBg` collector | [telemetry.lxl](lexell/kernel-poc/kernel/telemetry.lxl) · [lexwatch.lxl](lexell/kernel-poc/user/lexwatch.lxl) |
| APM service maps & network metrics | Datadog APM / Infrastructure | Per-edge `NetWatchSlab` HDR histograms, L7 HTTP/PGv3 & M:N-safe `WLM` | [netwatch.lxl](lexell/kernel-poc/kernel/netwatch.lxl) · [cold.lxl](lexell/kernel-poc/kernel/cold.lxl) |
| Crash grouping & flight recorder | Sentry / Rollbar | `PT_NOTE` BuildID, `FlightRecorder`, Smart `SymptomHash`, exponential `DAE`, `lexctl ffdc capture` | [lexwatch_ffdc.lxl](lexell/kernel-poc/user/lexwatch_ffdc.lxl) · [elf.lxl](lexell/kernel-poc/kernel/elf.lxl) |
| Log aggregation & search | Splunk / Datadog Logs / Loki | Zero-scrape pipe + binary capture, columnar `zstd` `.lwchunk` store + 2 KiB Bloom | [lexwatch_logs.lxl](lexell/kernel-poc/user/lexwatch_logs.lxl) |
| Continuous profiler & dashboards | Pyroscope / Grafana | Ring-0 `%rbp` + pre-parsed `.eh_frame` flat table + `LexView` `.lexsh`/`.lexd` UI | [lexwatch_prof.lxl](lexell/kernel-poc/user/lexwatch_prof.lxl) · [lexwatch_ui.lxl](lexell/kernel-poc/user/lexwatch_ui.lxl) · [lexwatch.lexsh](lexview/web/demos/lexwatch.lexsh) |
| Domain metrics & alerting | Custom exporters + Alertmanager | Local `AF_UNIX` OTLP + `/metrics` shim, 4 SLO webhooks, AES-256-GCM dead-man's-switch | [lexwatch_edge.lxl](lexell/kernel-poc/user/lexwatch_edge.lxl) |
| Multi-org & multi-team isolation | Separate Datadog orgs / Splunk indexes / RBAC proxies | Signed `TeamGrant.orgName`/`orgAdmin`, fail-closed RBAC, per-`(org,team)` SHAKE256 + AES-256-GCM `.lwchunk` v2 vaults & quotas | [lexwatch_tenant.lxl](lexell/kernel-poc/user/lexwatch_tenant.lxl) · [lexplex_api.lxl](lexell/kernel-poc/user/lexplex_api.lxl) |
| Time-series history, baselines & charts | Prometheus TSDB / Datadog Anomaly Monitors / Grafana | Multi-resolution `10s/1m/15m` encrypted `.lwts` TSDB, 24h seasonal Welford baselines, native `LexView` WebGL2 `chart` & `sparkstrip` | [lexwatch_tsdb.lxl](lexell/kernel-poc/user/lexwatch_tsdb.lxl) · [layout.lxl](lexview/engine/layout.lxl) |
| Multi-node federation & `.so`/JIT symbols | Thanos / VictoriaMetrics cluster + Parca symbolizer | 3–16 node scatter-gather peer federation (`/watch/federated/triage/...`), `/proc/<pid>/maps` `.so` + `/tmp/perf-<pid>.map` JIT symbolizer | [lexwatch_fed.lxl](lexell/kernel-poc/user/lexwatch_fed.lxl) · [lexwatch_prof.lxl](lexell/kernel-poc/user/lexwatch_prof.lxl) |

---

## Run the Live Demo & Reproduce Screenshots

Everything runs locally on a single Linux workstation with zero root privileges and zero external services:

```bash
# 1. Build lxlc if not already built
lexell/compiler/build.sh

# 2. Launch the interactive live LexWatch + LexView WebGL2 triage UI
python3 lexell/kernel-poc/tools/demo_lexwatch.py --port 8099
# Open http://127.0.0.1:8099/lexwatch.html
# Try clicking services in the topology rail, switching views, typing
# "10.198.42.207" or "ORD-77319044821" in the Bloom search bar, or clicking "Capture FFDC".

# 3. Re-capture all 8 real WebGL2 screenshots headlessly via Chromium
python3 lexell/kernel-poc/tools/demo_lexwatch.py --screenshots lexell/docs/lexwatch/img
```

---

## Deterministic Verification Suite

Every phase has an independent, deterministic single-machine test suite (injectable virtual clocks, real compiled `-O2 -fomit-frame-pointer` ELF fixtures, zero-lock `objdump` gates, and real `LexView` engine validation):

```bash
# Kernel ABI, 718 _Static_asserts & module DAG tier verification
python3 lexell/kernel-poc/tests/verify_abi.py

# Phase 1: Split SMF rings, 100k flood isolation, 0 LOCK/XCHG & unified collector pipeline
python3 lexell/kernel-poc/tests/test_lexwatch_ring.py

# Phase 2: L4/L7 HTTP+PGv3, HDR histograms, sIdx>=512, M:N WLM & LWN1 slab export
python3 lexell/kernel-poc/tests/test_lexwatch_net_wlm.py

# Phase 3: ELF BuildID, PTE_MMIO-safe copyFromUserRamNoAlloc, pipe tail peek & DAE/FFDC
python3 lexell/kernel-poc/tests/test_lexwatch_ffdc.py

# Phase 4: Zero-scrape pipes, 25.9x zstd columnar chunks, 2 KiB Bloom (0% FN, 96% skip) & disk reload
python3 lexell/kernel-poc/tests/test_lexwatch_logs.py

# Phase 5: Ring-0 %rbp walk, .eh_frame flat table on -O2 -fomit-frame-pointer & PIE, LexView parse gate
python3 lexell/kernel-poc/tests/test_lexwatch_prof_ui.py

# Phase 6: AF_UNIX OTLP/HTTP, /metrics scrape, 4 SLO webhooks & AES-256-GCM CSPRNG dead-man's-switch
python3 lexell/kernel-poc/tests/test_lexwatch_edge.py

# Multi-Org & Multi-Team Separation: PQC TeamGrant orgName/orgAdmin, 403 RBAC, AES-256-GCM v2 vaults & quotas
python3 lexell/kernel-poc/tests/test_lexwatch_multitenant.py

# Multi-Resolution TSDB, 24h Seasonal Baselines, Encrypted .lwts & Live HTTP Probe GPU Charts
python3 lexell/kernel-poc/tests/test_lexwatch_tsdb.py

# 100% Real Production Daemon E2E (zero synthetic fixtures: live HTTP + real SIGABRT ELF + OTLP AF_UNIX + cold restart reload)
python3 lexell/kernel-poc/tests/test_lexwatch_live_e2e.py

# 3-Node Multi-Tenant Cluster Federation (3 live daemons, deduped cross-node SymptomHash, 403 cross-org, graceful node outage)
python3 lexell/kernel-poc/tests/test_lexwatch_federation.py

# Real LexPlex <-> LexWatch Wire Integration (actual lexplex_runtime.watchNotifyTenant/Post/Revoke + HMAC-V2 + node-wide shares)
python3 lexell/kernel-poc/tests/test_lexwatch_lexplex_wire.py

# Real Live QEMU/KVM Boot Gate on LexKernel (SYS_LEXELL_WATCH_ATTACH/CTL, hardware SIGSEGV, 14 APIC timer ticks, zero leaked pages)
python3 lexell/kernel-poc/tests/test_lexwatch_qemu.py

# Full kernel subsystem regression suite (includes syscall compatibility doc check)
python3 lexell/kernel-poc/tests/test_kernel_subsystems.py
```

---

## Related Documentation

- **[LexKernel](LEXKERNEL.md)** — shared-nothing x86-64 kernel, `CoreColdState`, `uaccess`, `LexRing`, and [syscall compatibility map](lexell/docs/lexkernel/syscall-compatibility.md) (`SYS_LEXELL_WATCH_ATTACH`, `SYS_LEXELL_WATCH_CTL`)
- **[LexPlex](LEXPLEX.md)** — cluster supervisor, `lexctl ffdc capture <service>`, and [fleet operations](lexell/docs/lexplex/fleet-upgrades-and-ops.md)
- **[LexView](LEXVIEW.md)** — WebAssembly + WebGL2 surface compositor rendering [lexwatch.lexsh](lexview/web/demos/lexwatch.lexsh) and live `.lexd` triage streams
