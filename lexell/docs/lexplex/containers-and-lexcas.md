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

## 1. How an Unchanged Docker/OCI Container Actually Runs (Example: Node.js)

If you hear *"4 ms container deploys and ~636 KB of extra RAM without Docker or `overlayfs`"*, the natural reaction is skepticism: **where do `/usr/bin/node`, `/usr/lib/libc.so.6`, and `/app/server.js` actually live on the server, and how does the container start?**

Every path inside your container works the exact same way a standard Linux process expects — with **zero `overlayfs` mounts and zero container runtime daemons**:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-plex-lexcas-paths-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-plex-lexcas-paths-light.svg">
  <img alt="Diagram showing two unchanged Node.js OCI containers (checkout-web and billing-api) resolving standard Linux paths through Ring-0 applyChroot to hardlinked ext4 inodes in /mnt/var/lexcas/files and sharing physical read-only RAM pages via lexfsd" src="../charts/lexkernel-plex-lexcas-paths-light.svg">
</picture>

1. **Import your existing Docker/OCI image once on your laptop or CI:**
   ```bash
   docker save my-node-app -o app.tar
   lexctl import oci app.tar -o ./rootfs/checkout-web   # Flattens OCI layers, preserving paths, modes & symlinks
   lexctl up -f lex.yaml                                # Uploads only missing 64 KiB SHA-384 chunks
   ```
   `lexctl` splits every regular file into immutable `64 KiB` post-quantum-strength **`SHA-384`** chunks (enforced under `--crypto-profile=cnsa2-strict`; `SHA-256` also accepted under `hybrid-pqc`), writes a `LexManifest` listing every path, permission, symlink (`ld-linux-x86-64.so.2`), and entrypoint (`/usr/bin/node`), and uploads **only the chunks the cluster doesn't already store**. If another container on the cluster already uses Node.js + `glibc`, deploying your `160 MB` Node app transfers only the few kilobytes of your changed `/app/server.js`.
2. **Materialize paths on the target server via plain POSIX hardlinks (zero mounts):**
   On the target server's normal `ext4` disk (`/mnt/var/lexcas/`), `lexplex` stores each unique file **once** under `/mnt/var/lexcas/files/<sha384>`, then builds the container's directory tree under `/mnt/var/lexcas/r/<id>/` using instant **POSIX hardlinks (`link(2)`)** and symlinks:
   - `.../usr/bin/node` → hardlink to `/mnt/var/lexcas/files/<hash-of-node>` (stored once on disk)
   - `.../usr/lib/libc.so.6` → hardlink to `/mnt/var/lexcas/files/<hash-of-libc>` (stored once on disk)
   - `.../app/server.js` → hardlink to `/mnt/var/lexcas/files/<hash-of-server.js>`
   - `lexplex` then creates private per-container paths inside that directory: writable `/tmp` (`chmod 1777`, owned by the container's UID), `/etc/resolv.conf` (pointing to local `:53` LexPlex DNS), and `/run/team-secrets/<KEY>` (`chmod 0400`, decrypted for that team only).
3. **Start the container (`fork` → sandbox → `chroot` → drop caps → `execve`):**
   `lexplex` forks a child, attaches its Ring-0 **`ServiceCtx`** sandbox (non-root `uid = 10000 + serviceId`, memory cap, WLM priority, team ID), calls `chroot("/mnt/var/lexcas/r/<id>")` + `chdir("/")`, permanently drops privileged capabilities (`CAP_SYS_MOUNT`, `CAP_NET_PRIV`), and runs `execve("/usr/bin/node", ["/usr/bin/node", "/app/server.js", ...])`.
4. **Transparent Ring-0 path resolution (`applyChroot`):**
   Once running, Node.js and the Linux dynamic linker see a completely normal Linux root filesystem:
   - Every path is normalized (collapsing `..` so nothing can escape `/`).
   - `/proc` and `/dev` route directly to LexKernel's virtual tables (`/proc` is filtered by `SVC_ISO_PROC` so the container only sees its own PIDs; raw block devices are blocked).
   - Every other path (`/usr/bin/node`, `/usr/lib/libc.so.6`, `/app/server.js`, `/tmp`, `/etc/resolv.conf`, `/run/team-secrets/*`) simply has `ServiceCtx.rootDir` prepended in Ring 0.
5. **Eager verification before `Active`:** `QOS_CRITICAL_SYS` and `QOS_LATENCY_SLA` services verify 100% of `SHA-384`/`SHA-256` chunk digests on local NVMe before transitioning to `Active`, eliminating lazy pull stalls on the first user request.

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
| **`SVC_ISO_NET` & Mgmt Fence** | Port `bind()` restricted to assigned service ports, `extra_ports` among them; Ring 0 blocks TCP/UDP to `9440..9442` | `EACCES` (`errno = 13`) |
| **Task & Fork-Bomb Cap** | Per-service `maxTasks` ceiling enforced on `fork()` / `clone3()` | `-EAGAIN` |
| **Hard Memory Quota** | Per-process/service `memUsedPages <= memLimitPages` in `pmm.lxl` | `-ENOMEM` (no noisy-neighbor host OOM) |

**Automated Garbage Collection (`POST /cas/gc`):** As services roll forward (`v1 → v2 → v3`), signed mark-and-sweep `LexCAS` GC traces all live and pinned rollback placements in Raft, atomically unlinking retired container roots and unreferenced `64 KiB` chunks without disturbing running containers.

---

## 4. Trade-Offs & Boundaries (The One Caveat vs. Docker)

- **Read-only container rootfs:** Everything inside `/usr`, `/lib`, and `/app` works identically to Docker with **one intentional difference** — the container's root filesystem is read-only by design (shared hardlinks in `/mnt/var/lexcas/files/` are owned by root while containers execute as unprivileged `uid >= 10000`, so one container can never mutate a shared library). Mutable runtime files go to the container's private writable `/tmp` or an explicit persistent data directory.
- **Start command in `lex.yaml`:** Today `lexctl import oci` flattens the OCI filesystem layers while you declare `entrypoint` and `args` explicitly in your 10-line `lex.yaml`.

---

## 5. Verified Live Telemetry (Gates 48, 51 & 59)

- **Gate 51 (`glibc` Multi-File OCI Dedup):** Two distinct `3.76 MiB` dynamic `glibc` OCI container trees (`oci-web` + `oci-worker`): cold deploy **`185 ms`** (`62/62` chunks), warm deduplicated deploy **`4 ms`** (**`99.5%` dedup** — `59` chunks / `3.75 MiB` shared via hardlinks, only **`17 KiB`** transferred); `8` concurrent containers verified at **`636 KiB` incremental RAM/container** with `0` leaked physical frames.
- **Gate 59 (`ServiceCtx` & `LexCAS` GC):** Verified `uid=10000+serviceId`, `/proc` hiding (`ENOENT`), cross-tenant `kill` fence (`ESRCH`), unauthorized `bind` (`EACCES`), fork-bomb cap (`-EAGAIN`), and `v1 → v2 → v3` `POST /cas/gc` freeing `v1`-only chunks (`140,897` bytes freed) while keeping `v2` + `v3` live.

```bash
python3 lexell/kernel-poc/tests/test_lexplex_3node.py
```

*Next: [Networking: Who Can Reach What, DNS, Encryption and `LexWire` →](networking-and-lexwire.md)*
