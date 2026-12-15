# LexKernel & LexPlex: Post-Gate-52 Architectural Review & Agent Implementation Plan

**Recorded:** 2026-12-14 (actively executing alongside Gates 53–55 server-runtime push)
**Current Live Baseline:** Gates 0–54 passing on `main` (`99db9e4d`) — 55 live QEMU/KVM gates (`0` leaked frames, `0 LOCK`, `0` kernel SIMD, `< 12 KiB` static stack depth):
- Gates 0–46: Single-node LexKernel + Ring-3 `ext4` + `LexVFIO` + `LexVM`
- Gates 47–52: 3-node live KVM `LexPlex` cluster (`Raft`, `LexCAS`, `LexWire`, sub-millisecond failover, canary `kexec_core`, multi-file OCI dedup, auto-VIP + embedded UDP-53 DNS)
- Gate 53 (`6c24ddf0`): Unmodified **Go 1.27.4** multi-goroutine `net/http` + JSON server (`0.60 s`, `live_pages=58`)
- Gate 54 (`99db9e4d`): Unmodified **PostgreSQL 18.7** (`initdb` + multi-process `postgres` + `psql` TCP ACID SQL, `4.66 s`, `192,597` syscalls, `e2fsck=0`, `live_pages=58`)
- Gate 55 (in progress): Unmodified **Node.js 26.14** (V8 JIT + `libuv` + `http.createServer` + `crypto` + `fs.promises`, `200+` Linux syscalls)

**Ring-0 Footprint & Approved Budget:** `31,543` LOC after Gate 54 against the **`< 37,000` LOC ceiling** (`5,457` LOC headroom remaining; revised from `< 35,000` after the Ring-3 block frontend and USB hardening work).

---

## 1. Watchlist Audit Status (Section 3 Edge Cases vs. Current `main`)

| # | Edge Case Identified in Post-Gate-52 Audit | Current Status |
| :--- | :--- | :--- |
| **1** | `CLONE_FILES` snapshot instead of live shared FD table | **FIXED in Gate 53 (`6c24ddf0`)** — `Tcb.fdOwnerIdx` / `CoreLocal.fdOwner` routes all FD ops through the thread-group leader |
| **2** | Cross-core `CLONE_THREAD` wiping FDs/signals & forbidding nested `clone()` | **FIXED in Gate 53 (`6c24ddf0`)** — Core-0 pinning when `net.ready \|\| lexfs.mounted != 0` + `OP_CLONE_THREAD_REQ/ACK` |
| **3** | `MAX_MMAP_BYTES = 64 MiB` & `1 GiB` `mmapNext` stride overlapping V8 4 GiB cage | **PARTIALLY FIXED (`64 GiB` stride + `1 GiB` cap in Gate 53); `64 GiB` `PROT_NONE` + hint/shared `mmapNext` in Gate 55** |
| **4** | `PTE_SHARED` bit collision with `PTE_MMIO` (`1 << 10`) & lazy `MAP_SHARED` divergence | **FIXED in Gate 54 (`99db9e4d`)** — `PTE_SHARED = 1 << 11`, eager zeroed frames for `MAP_SHARED \| MAP_ANONYMOUS`, shared across `fork()` via `incRef` |
| **5** | Missing cross-core TLB shootdown in `SYS_MPROTECT` | **FIXED in Gate 53 (`6c24ddf0`)** — `performTlbShootdown` added to `handleMprotect` and fixed `handleMmap` |
| **6** | `SYS_SIGALTSTACK` stub & FXSAVE/XMM clobbering on `rt_sigreturn` | **`SYS_SIGALTSTACK` + `SA_FLAG_ONSTACK` FIXED in Gate 53; FXSAVE/FXRSTOR 512B save/restore queued into Gate 55** |
| **7** | `madvise(MADV_DONTNEED)` no-op corrupting Go heap scavenger | **FIXED in Gate 53 (`6c24ddf0`)** — `detachUserStep(..., replaceWithDemand=true)` frees private anon frames back to `PTE_DEMAND` (+ preserves `PTE_SHARED` in Gate 54) |
| **8** | `128`-byte path truncation in `tryPrepareLexFsPath` / `LexFsReq` | **QUEUED in Gate 55** — widen `LexFsReq.path`/`path2` & `lexfsd.c` to `256` bytes while keeping static stack `< 12 KiB` |
| **9** | `TCP_NODELAY`, `SO_ERROR`, non-root `geteuid()`, `fsync()` on `FD_LEXFS_DIR` | **Real `uid`/`euid`/`gid`/`egid` & `fsync` FIXED in Gate 54; `TCP_NODELAY` & `SO_ERROR` queued into Gate 55** |

---

## 2. Non-Negotiable Guardrails (`< 37,000` Ring-0 LOC Ceiling)

- **Keep TCP/IP, `epoll`, `VipRoutePage`, and `LexWire` in Ring 0 (`kernel/net.lxl` + `kernel/syscall_net.lxl`).** Do NOT extract TCP to a Ring-3 daemon (avoids double `CR3` switch + double SHM copies + `EPOLLET` lost-wakeup races).
- **Keep Permanently in Ring 3:** Vendor NIC/USB/GPU drivers (`LexVFIO` + IOMMU), on-disk filesystems & page caches (`lexfsd`), VM device models (`lexvmm`), ACPI AML, and cluster orchestration (`lexplex`).
- **Hard Binary & ABI Invariants:** `0` atomic `LOCK`, `0` Ring-0 `XMM/YMM/ZMM`, `0` raw function pointers in `CoreLocal`/VFS, `< 12 KiB` static acyclic stack depth, `CoreLocal <= 196,608` (shrinking to `<= 65,536` in Track 3 `H2`), `0` leaked physical frames, `e2fsck -fn` exit `0`.

---

## 3. Queued Engineering Tracks (Executed Immediately After Gate 55 Node.js)

### Track 1 (Milestone S7A): De-Monolith `user/lexplex.lxl` & Dynamic `3..16`-Node Cluster Membership
- Extract `runProbe..runProbe52` and `persistentVipLoadLoop` (`L3421..4745`) out of `user/lexplex.lxl` into `user/lexplex_probe.lxl` (test-only driver); remove debug routes `POST /saturate` and `POST /run-client` from production `lexplex`.
- Split `user/lexplex.lxl` (`4,982` LOC) into 7 focused modules: `lexplex.lxl`, `lexplex_conf.lxl`, `lexplex_gossip.lxl`, `lexplex_dns.lxl`, `lexplex_runtime.lxl`, `lexplex_ingress.lxl`, `lexplex_api.lxl`.
- Parameterize `lexplex keygen --nodes N --base-ip <cidr>` ($3 \le N \le 16$) and implement single-step Raft `ConfChange` (`POST /cluster/nodes` -> `TREE_NODES`) with `3`- or `5`-node `Voter` quorum + authenticated `Learner` replicas for nodes `6..16` (with automatic promotion on voter decommission).
- Acceptance: `lexplex` max RSS `<= 652 KiB`; Gates 47–52 pass via `lexplex_probe.lxl` + live dynamic join/eviction gate.

### Track 2 (Milestone S7B): Lock Down Control HTTP API (`:9442`), Tenant Management-Plane Fencing & Typed JSON
- Require Ed25519 request signing (`X-Lex-Auth-Role`, `X-Lex-Timestamp` `+/- 60 s`, `X-Lex-Nonce` `4,096`-slot replay ring, `X-Lex-Signature`) on `:9442`, add signed `lexplex ctl` subcommands, bump `lexplex_auth_failures_total`, emit RFC 5424 `MSGID=AUTH_REJECT`.
- Bind `:9440` and `:9442` strictly to `cfg.ip` and reject tenant (`ServiceCtx.serviceId != 0`) `connect`/`sendto`/`sendmsg` to management ports `9440..9442` in Ring-0 `kernel/syscall_net.lxl` with `-EACCES`.
- Replace ad-hoc substring JSON parsers (`parseJsonField`/`parseJsonInt`/etc.) in `lexplex*.lxl` and `lexcas.lxl` with derived Lexell `Serialize`/`Deserialize` records.

### Track 3 (Milestone H2): Scale Ring-0 Per-Core & Cluster Table Ceilings for 64-Core Blades
- Widen `MAX_CORES = 64` (`u64` `hotswapAckedMask` / `sharedCr3Mask`), bump `CORE_SCHEMA_V1 -> CORE_SCHEMA_V2`, boot-carve `SpscRing` pairs only for active `0..cpuCount`.
- Move `tcbs` (`MAX_TCBS = 256`/core) to boot-carved `tcbsPhys: u64` (shrinking `CoreLocal <= 65,536 B`) and `CoreNet.sockets` (`MAX_SOCKETS = 512`/core = `32,768`/blade) to boot-carved `socketsPhys: u64` with lazy `64 KiB` RX/TX ring allocation.
- Expand `VipRoutePage` to a 16-page (`64 KiB`, `2,048`-slot) O(1) open-addressed power-of-two hash table (`VIP_MAX_ENTRIES = 1,024`) flipped atomically via `SYS_LEXELL_SET_VIP_TABLE`.

### Track 4 (Milestone S8): Harden Multi-Tenant Container Isolation & `LexCAS` Garbage Collection
- Extend `ServiceCtx` with `uid`/`gid` (default `10000 + serviceId`), `maxTasks: u16` (`-EAGAIN` fork-bomb cap), and `isolationFlags: u16` (`SVC_ISO_PROC` hides foreign `/proc/<pid>`, `SVC_ISO_SIGNAL` returns `-ESRCH` on cross-service `kill`/`tgkill`, `SVC_ISO_NET` fences tenant `sysBind`).
- Implement mark-and-sweep `casGc` in `user/lexcas.lxl` & `user/lexplex_runtime.lxl` retaining active + $N-1$ rollback manifests, sweeping retired `/var/lexcas/roots/<svc>-<old_gen>` trees and aged unreferenced chunks, exposing `POST /cas/gc` + Prometheus counters.

### Track 5 (Milestone P7): Close `LexDB` `QD=1` OLTP Gap vs. Linux & Wire Native `lexring` into `lexdb.lxl`
- Add fused `LXL_KICK_F_WAIT_ONE` bounded SLA poll (`~4 us` / `~15,000` TSC cycles) in `kernel/lexring.lxl` for `QOS_CRITICAL_SYS`/`QOS_LATENCY_SLA` `BLK_READ_4K` + inline `LXL_OP_VERIFY_CRC32C` returning in a single `sysretq`.
- Wire native `LexRing` backend (`LXL_LEXRING=1`, auto-enabled when `/proc/lexkernel` exists) into `lexell/cmd/lexdb_disk.lxl` using `2 MiB` HugePage DMA arenas, verifying `0` Linux instruction regression (`perf stat -e instructions:u`, `LXL_HASH_SEED=1`).
- Acceptance: Suite 7A `> 39,500 QPS` (`<= 25 us` P50, `<= 42 us` P99) at fixed `3.8 GHz` -> **8/8 benchmark sweep vs. Linux 7.3.6**.
