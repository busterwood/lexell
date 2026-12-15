# Deduplicated Linux Containers, Memory Sharing & Multi-Tenant Isolation (`LexCAS`)

*[← Back to LexPlex Overview](../../../LEXPLEX.md) · [LexKernel Overview](../../../LEXKERNEL.md)*

Standard OCI/Docker deployments bundle an application and an entire Linux userspace (`libc.so.6`, `libm.so.6`, OpenSSL, language runtimes) into `100–500 MiB` compressed tarballs, pull them across the network, unpack them onto `overlayfs` layers, and fault separate page-cache copies into RAM. Even when 30 containers on a node share identical system libraries, routine deploys take seconds and waste hundreds of megabytes of disk and memory.

**`LexCAS`** replaces tarballs, `containerd`, and `overlayfs` with **64 KiB content-addressed Merkle manifests**, **shared `ext4` hardlinks**, **zero-copy hardware write-protected RAM sharing**, and **Ring-0 `ServiceCtx` multi-tenant isolation** — running both native Lexell binaries and unmodified dynamically-linked Linux (`glibc`) container trees.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-oci-vs-lexcas-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-oci-vs-lexcas-light.svg">
  <img alt="Contrasting Traditional Docker/OCI container cold deploy times (2,000-10,000 ms) and duplicated library RAM against LexCAS (4 ms warm deploy, 636 KB per extra dynamic glibc container)" src="../charts/lexkernel-plex-oci-vs-lexcas-light.svg">
</picture>

---

## 1. Content-Addressed 64 KiB Chunks & `4 ms` Warm Deploys

1. **4 KiB Merkle Root Manifests (`LexManifest`):** `lexctl up` / `lexpack` hashes any static binary or multi-file unpacked OCI container rootfs into immutable `64 KiB` post-quantum-strength **`SHA-384`** chunks (enforced under `--crypto-profile=cnsa2-strict`; `SHA-256` also accepted under `hybrid-pqc`) stored under `/var/lexcas/chunks/<aa>/<digest>`, preserving POSIX paths, permissions, and symlinks (`ld-linux-x86-64.so.2`, `libc.so.6`, `/etc/*`).
2. **Delta-only network transfer & `ext4` hardlink assembly:** When a node schedules a manifest, `lexplex` checks its local chunk store and fetches *only* missing `64 KiB` chunks from peers. Container root directories are materialized instantly via shared `ext4` inode hardlinks — **zero tarball decompression and zero `overlayfs` indirection**.
3. **Eager verification before `Active`:** `QOS_CRITICAL_SYS` and `QOS_LATENCY_SLA` services verify 100% of `SHA-384`/`SHA-256` chunk digests on local NVMe before transitioning to `Active`, eliminating lazy pull stalls on the first user request.

---

## 2. `636 KiB` Incremental RAM via Zero-Copy `SHARE_RO` Pages

Because identical libraries across different containers resolve to the **exact same `ext4` inode** inside `lexfsd`, [LexKernel's user-space storage cache](../lexkernel/userspace-drivers-and-storage.md) maps the same physical 4 KiB RAM pages into every container's virtual address space using hardware write-protected `GRANT_MODE_SHARE_RO` PTEs:

- **Zero bytes copied** across containers loading `glibc`, V8, Python, or PostgreSQL shared libraries.
- **Hardware enforced immutability:** Any attempt by a compromised process to write to a shared code/library mapping triggers an immediate CPU page-fault (`SIGSEGV`).
- **Measured live across 8 concurrent `glibc` containers:** Pinning `851` shared read-only pages (`3.4 MiB`, `78,181` cache hits) once in RAM added just **`636 KiB` of incremental RAM per extra running Linux container**.

---

## 3. Multi-Tenant `ServiceCtx` Isolation & Mark-and-Sweep GC

Running without Docker or Linux namespaces does **not** mean running unsandboxed processes. Every container executes inside an isolated `chroot` rootfs under an 84-byte kernel **`ServiceCtx`** capability sandbox (carrying its locked `teamId` for fail-closed Ring-0 VIP ACLs):

| Isolation Boundary | Kernel Enforcement Mechanism | Result on Violation |
|---|---|---|
| **Non-root UID/GID** | Spawned as `uid = 10000 + serviceId` (real per-TCB credentials) | Standard POSIX permission isolation |
| **`SVC_ISO_PROC`** | `/proc` virtual filesystem filters foreign PIDs by `serviceId` | `ENOENT` (tenants cannot see neighbor processes) |
| **`SVC_ISO_SIGNAL`** | Cross-service `sys_kill` / signal delivery blocked | `ESRCH` |
| **`SVC_ISO_NET` & Mgmt Fence** | Port `bind()` restricted to assigned service ports; Ring 0 blocks TCP/UDP to `9440..9442` | `EACCES` (`errno = 13`) |
| **Task & Fork-Bomb Cap** | Per-service `maxTasks` ceiling enforced on `fork()` / `clone3()` | `-EAGAIN` |
| **Hard Memory Quota** | Per-process/service `memUsedPages <= memLimitPages` in `pmm.lxl` | `-ENOMEM` (no noisy-neighbor host OOM) |

**Automated Garbage Collection (`POST /cas/gc`):** As services roll forward (`v1 → v2 → v3`), signed mark-and-sweep `LexCAS` GC traces all live and pinned rollback placements in Raft, atomically unlinking retired container roots and unreferenced `64 KiB` chunks without disturbing running containers.

---

## 4. Trade-Offs & Boundaries

- **Immutable container rootfs:** Container root filesystems in `LexCAS` are content-addressed and read-only by design (mutable scratch files go to private `/tmp` or explicit persistent data directories). Applications that self-modify binaries inside `/usr/bin` at runtime must write to scratch/data paths instead.

---

## 5. Verified Live Telemetry (Gates 48, 51 & 59)

- **Gate 51 (`glibc` Multi-File OCI Dedup):** Two distinct `3.76 MiB` dynamic `glibc` OCI container trees (`oci-web` + `oci-worker`): cold deploy **`185 ms`** (`62/62` chunks), warm deduplicated deploy **`4 ms`** (**`99.5%` dedup** — `59` chunks / `3.75 MiB` shared via hardlinks, only **`17 KiB`** transferred); `8` concurrent containers verified at **`636 KiB` incremental RAM/container** with `0` leaked physical frames.
- **Gate 59 (`ServiceCtx` & `LexCAS` GC):** Verified `uid=10000+serviceId`, `/proc` hiding (`ENOENT`), cross-tenant `kill` fence (`ESRCH`), unauthorized `bind` (`EACCES`), fork-bomb cap (`-EAGAIN`), and `v1 → v2 → v3` `POST /cas/gc` freeing `v1`-only chunks (`140,897` bytes freed) while keeping `v2` + `v3` live.

```bash
python3 lexell/kernel-poc/tests/test_lexplex_3node.py
```

*Next: [Built-In DNS, Zero-Overlay Routing & Cross-Server Priority (`LexWire`) →](networking-and-lexwire.md)*
