# Taskman

**A native Linux Task Manager written in Lexell and rendered by LexUI — built to answer *"What's using all my X?"* across CPU, Memory, Disk, Wi-Fi/Network, GPU, and system pressure.**

Taskman takes the familiar visual clarity of Windows 11 Task Manager and rethinks it for modern Linux: a single unified left rail with live hardware mini-sparklines, an **Overview** default landing tab backed by a **30-second rolling window** for every process, per-monitor **"What's Using X?"** consumer tables paired directly with 60-second GPU vector graphs, and a **universal 5-graph 30-second drawer** docked across every view (including systemd services and startup apps).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/taskman/taskman-overview-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/taskman/taskman-overview-light.png">
  <img alt="Taskman Overview default tab showing 6 live sparkline cards, Top 20 rolling 30s consumers, and the universal 5-graph 30s drawer" src="lexell/docs/taskman/taskman-overview-dark.png">
</picture>

## Why it's different

- **Answers *"What's using all my X?"* in one click.** Every hardware monitor (`CPU`, `Memory`, `Disk`, `Wi-Fi / Net`, `GPU`, `PSI / Temp`) lives directly in the bottom half of the left rail with a live mini-sparkline — no nested double sidebar. Clicking any monitor (or any Overview card) opens its 60-second vector graph paired directly above a live 30-second consumer table for that exact resource.
- **Time-travel / click-to-scrub on every graph.** Click any point on any graph (Overview sparklines, 60-second Monitor graphs, CPU logical core sparklines, or any of the 5 Selected-Row Drawer mini-graphs) to pause the entire app and rewind every view, stat card, consumer table, and `hwmon` temperature/sensor reading to that exact second. A synced vertical cursor marks the timestamp across every graph simultaneously (including the left rail), and you can step backward/forward with clicks, `←`/`→` (`Shift+←`/`→` for 5s), or the Time-Travel Control Bar before clicking **Resume Live** (or pressing `Space`/`Esc`).
- **30-second rolling window for every process (including recently exited ones).** Instead of jittery 1-second snapshots, Taskman maintains a 30-second circular ring per `(pid, starttime)` across CPU, Memory RSS, Disk R/W, Network Rx/Tx, GPU VRAM/Engine, and context switches. Short-lived compilers and build jobs stay visible for up to 30 seconds after exiting (toggleable with **Exited `<30s`**).
- **Dual CPU scale + `1c MAX` single-core bottleneck detection.** Every CPU table shows both **whole-machine %** (`0–100%`, matching the system CPU graph) and **Core Load** (`1.00c (100%)` + 30s CPU-seconds). Single-threaded workloads pegging one core get an unmistakable **`1c MAX`** badge and a dashed red `1.0c` ceiling line in the drawer.
- **Universal 5-graph 30-second drawer.** Select any row on Overview, Processes, Details, Services, Startup Apps, Users, or any Monitor page to inspect its synchronized 30-second `CPU`, `Memory`, `Disk R/W`, `Network`, and `GPU / Ctx Sw` mini-graphs along with one-click `Inspect`, `Efficiency`, and `End Task` actions.
- **Unprivileged Linux telemetry that actually works:**
  - **Per-process Wi-Fi / Network**: uses Linux `NETLINK_SOCK_DIAG` (`INET_DIAG_INFO` → `struct tcp_info` `bytes_sent`/`bytes_received`/`rtt`) mapped via `/proc/[pid]/fd` socket inodes with loopback excluded — no root, eBPF, or packet capture required — plus an explicit unattributed remainder row highlighting active UDP/QUIC processes.
  - **Per-process GPU & VRAM**: reads cached `/proc/[pid]/fdinfo/*` (`drm-resident-vram`, `drm-resident-gtt`, `drm-engine-*`) unprivileged on `amdgpu` / `i915` / `xe` / `nouveau`.
  - **Root systemd service Disk I/O**: reads world-readable cgroup v2 `cpu.stat`, `memory.current`, and `io.stat` under `/sys/fs/cgroup/system.slice/*.service/`.
  - **Linux-native vitals**: `/proc/pressure/{cpu,memory,io}` (PSI stall %), ZRAM compression ratio, and `hwmon` temperature/power/fan sensors.
- **14 LexUI themes & GPU vector graphs.** All charts are rendered natively through LexUI Spec 07 retained vector canvases (`Canvas` / `PatchCanvas`) with host-side 120 Hz hover crosshairs, supporting dark and light themes including Obsidian Glass, Nordic Paper, Cupertino, Weissach, Ingolstadt, and more.

## Screenshots

### Overview (Nordic Paper Light Theme)

![Taskman Overview in Nordic Paper light theme](lexell/docs/taskman/taskman-overview-light.png)

### CPU Monitor — Overall & 16-Core Logical Grid

Each Monitor pairs a 60-second interactive vector graph (with live pointer hover crosshair and dual-series legends) directly above its 30-second consumer table. Toggle **View: Overall ↔ Logical Cores** to spot single-core saturation across every thread:

![Taskman CPU Monitor showing 60s overall graph, stats strip, and What's Using CPU table](lexell/docs/taskman/taskman-cpu-monitor.png)

![Taskman CPU Monitor switched to 16 Logical Cores grid](lexell/docs/taskman/taskman-cpu-cores.png)

### Processes (cgroup v2 App Grouping)

Groups running software into collapsible `Apps`, `Background`, and `System` categories using systemd cgroup v2 scopes, rolling up 30-second CPU, Memory (with 30s delta), Disk, Network, and GPU VRAM per multi-process app:

![Taskman Processes view with cgroup v2 app grouping](lexell/docs/taskman/taskman-processes.png)

### Services (`systemd` + cgroup v2)

Lists system and user systemd units with live status, memory, and cgroup v2 `io.stat` disk throughput, `journalctl` log inspection, and Start/Stop/Restart controls:

![Taskman Services view showing systemd units and live cgroup disk throughput](lexell/docs/taskman/taskman-services.png)

## Build and run

From the repository root:

```sh
./lexui/tools/build.sh
./lexui/out/taskman          # Launch GUI (starts private lexui-host automatically)
./lexui/out/taskman --once   # Print a one-shot CLI summary and exit
```

### Web monitoring over HTTP/3

Taskman can run as a browser-driven headless session:

```sh
./lexui/tools/build.sh
./lexui/out/taskman --listen 127.0.0.1:8443
# open https://127.0.0.1:8443/  (HTTP/3 preferred, HTTP/2/1.1 fallback)
```

`--listen` starts a private headless `lexui-host`; the browser is the window
(run plain `taskman` for the native desktop window). The browser receives the
host's exact 64-byte SDF quad instantiations, clip rectangles, glyph-atlas
uploads and image uploads, and renders them with WebGL2 using the same SDF
shader as the native host — so the monitoring UI is visually identical to the
desktop application. The canvas fills the browser viewport and is responsive:
on load and on browser resize it sends the viewport size and device pixel ratio
to the host, which re-lays out and re-renders Taskman at that size; the canvas
backing store maps 1:1 to device pixels rather than letterboxing a fixed frame.
The web mode is **read-only**: process signals, efficiency changes, service
actions and startup toggles are rejected by `readOnlyOps`; navigation, search,
theme switching, time-travel scrubbing, hover and process inspection remain
live. `--listen` cannot be combined with `--socket`. `--read-only` applies the
same mutating-action guard without starting the web listener.

#### TLS, ports and startup

- HTTPS/TLS 1.3 is required for HTTP/3. Without `--tls-cert`/`--tls-key`,
  Taskman generates a short-lived self-signed certificate for `localhost` and
  `127.0.0.1` with `openssl` under `$XDG_RUNTIME_DIR` (or `/tmp`); the browser
  will show a certificate warning. For trusted local HTTPS use `mkcert`/a local
  CA, or pass `--tls-cert PATH --tls-key PATH`. The generated certificate only
  names `localhost`/`127.0.0.1`; listening on another address needs a
  certificate with the matching SAN. Do not disable browser certificate
  verification globally just to use this mode.
- HTTP/3 uses UDP on the listener port; the same port also serves TCP TLS
  (`h2,http/1.1`) and advertises `Alt-Svc: h3=":PORT"`. A browser's first visit
  may use HTTP/2 and switch to HTTP/3 on a subsequent connection; keep both
  TCP and UDP reachable so HTTP/2/1.1 fallback still works when UDP is blocked.
- Every connected browser drives the same Taskman instance and UI state:
  navigation, pause/time-travel, search and theme changes are shared, not
  per-client. There is no session isolation. In web mode there is no native
  Taskman window; closing one browser tab does not stop Taskman.
- Stop Taskman with Ctrl+C in the terminal where it is running (or terminate
  its process). The listener and private host exit with it; a clean exit
  removes the temporary self-signed certificate directory. An unclean kill can
  leave the temporary directory behind.
- Implementation: `lexui/host/web_proto.lxl` (LXWF framing), `web_frame.lxl`
  (VkFrameBuilder capture, including a headless binary-only capture path),
  `web_hub.lxl` (shareable frame/input queues), `web_server.lxl` (HTTPS +
  HTTP/3 server), `lexui/web/index.html` and `lexui/web/app.js` (WebGL2
  renderer), embedded by `lexui/tools/gen_web_assets.py` into
  `lexui/host/web_assets.lxl`. `lexui-host --headless` runs the Linux platform
  without SDL/Vulkan while keeping IPC and the web server; browser resize
  input applies the viewport through the normal host layout path.

#### Security implications

**This mode is designed for local, trusted use. It has no authentication and
no authorization; do not expose it to the internet or an untrusted network
until auth, per-client sessions and network hardening are added.**

- **Anyone who can reach the listener gets the monitoring data.** There are no
  accounts, tokens, cookies, client certificates or access control. The frame
  stream contains the Taskman view: hostname, OS/kernel, CPU/memory/disk/network/
  GPU statistics, process PIDs/names/command lines/users/cgroups, service and
  startup entries, and service logs when opened. The browser endpoint makes
  that data readable to any client that can connect and fetch `/stream`.
- **The input endpoint is unauthenticated.** `/api/input` accepts keyboard,
  pointer and scroll events so the browser UI is interactive. There is no
  CSRF token, Origin check or session binding. A web page in the same browser
  (or any local/network client that can reach the port) may be able to send
  requests to the loopback listener. Treat the browser profile and local
  machine as trusted while the listener is running.
- **Read-only is a mutation guard, not a confidentiality boundary.**
  `readOnlyOps` rejects process signals, efficiency changes, service
  start/stop/restart and startup toggles, and `--listen` enables it for the
  whole Taskman instance (native window and browser alike). It does **not**
  hide process details, command lines or service logs, and navigation, search,
  pause/time-travel, theme changes and UI state changes remain available to
  any connected client. A process running with more OS privileges (for example
  root) will expose the telemetry that process can see.
- **TLS without a trusted certificate is not identity.** The default
  self-signed certificate provides encryption in transit but no trustworthy
  server identity; browser warnings are expected. TLS does not protect data
  after it reaches the browser, nor screenshots/recordings of the page.
- **Network exposure:** bind to `127.0.0.1` for localhost access. Binding to
  `0.0.0.0` or a LAN/WAN address exposes the unauthenticated listener to
  everyone who can route to that port; keep TCP and UDP firewalled and do not
  port-forward it. HTTP/3 runs on UDP and the fallback on TCP, so both matter.
- **Browser-side requirements:** the renderer needs WebGL2 and JavaScript
  served from the Taskman origin; it does not load third-party scripts. The
  host still relies on the browser and its extensions treating the page and
  TLS origin honestly.

These gaps are intentional for the initial local monitoring mode; future
internet-facing work needs authentication/authorization, per-client sessions,
CSRF/Origin protection on `/api/input`, rate limiting/audit logging, and a
trusted certificate with a deliberate exposure policy.

### CLI options

```text
Usage: taskman [options]
  --socket PATH   Connect to an existing lexui-host socket
  --delay MS      Sampling interval in milliseconds (default: 1000)
  --once          Take two samples 200ms apart, print summary, and exit
  --theme SLUG    Initial theme (auto, obsidian, nordic-paper, cupertino, ...)
  --listen ADDR   Start a read-only web UI (HTTP/3, HTTP/2 fallback)
  --tls-cert PATH Certificate for --listen (default: ephemeral localhost cert)
  --tls-key PATH  Private key for --tls-cert
  --read-only     Disable mutating actions without starting the web listener
  -h, --help      Show this help message
```

## Keyboard shortcuts

| Key | Action |
|---|---|
| `1` – `6` | Switch Views (`1` Overview, `2` Processes, `3` Details, `4` Services, `5` Startup Apps, `6` Users) |
| `Alt+1` – `Alt+6` | Jump directly to Monitor (`1` CPU, `2` Memory, `3` Disk, `4` Wi-Fi/Net, `5` GPU, `6` PSI/Temp) |
| `/` or `Ctrl+F` | Focus live search / filter input |
| `Space` | Pause / resume live sampling (also exits time-travel scrub mode) |
| `←` / `→` | Step time-travel scrub cursor backward / forward by 1 second (`←` from live pauses at `-1s`) |
| `Shift+←` / `Shift+→` | Step time-travel scrub cursor backward / forward by 5 seconds |
| `F2` | Cycle through all 14 LexUI themes |
| `Esc` | Close active modal → clear & unfocus search filter → resume from time-travel scrub → hide 30s drawer |

## Architecture & tests

Taskman separates pure zero-OS UI/state logic from Linux collectors so all rendering, interaction, layout sanity (`1280×820` and `1024×700`, dark and light themes), and ring-buffer math are verified deterministically offscreen:

- [`lexui/apps/taskman_types.lxl`](lexui/apps/taskman_types.lxl) — Pure snapshot, 30s ring, service history, and `TaskmanOps` interfaces.
- [`lexui/apps/taskman_state.lxl`](lexui/apps/taskman_state.lxl) — 30s per-process & service rolling-window engine, 60s system history rings, consumer ranking, and Disk/Net unattributed remainder math.
- [`lexui/apps/taskman_views.lxl`](lexui/apps/taskman_views.lxl) — Pure cgroup v2 app grouping, flat/tree Details builder, and column sorting.
- [`lexui/apps/taskman_graphs.lxl`](lexui/apps/taskman_graphs.lxl) — LexUI Spec 07 binary vector canvas encoders (sparklines, 60s big graphs, 30s mini-graphs with `1.0c` ceiling, Memory Composition Bar) and unit formatters.
- [`lexui/apps/taskman_gui.lxl`](lexui/apps/taskman_gui.lxl) — Pure LexUI state machine and layout/event builder (zero OS imports).
- [`lexui/apps/taskman_linux.lxl`](lexui/apps/taskman_linux.lxl), [`lexui/apps/taskman_net.lxl`](lexui/apps/taskman_net.lxl), [`lexui/apps/taskman_systemd.lxl`](lexui/apps/taskman_systemd.lxl) — Direct-syscall `/proc`/`sysfs`/`hwmon`/DRM `fdinfo`, `NETLINK_SOCK_DIAG` (`tcp_info`), and systemd/XDG/`logind` collectors.
- [`lexui/apps/lexui_taskman.lxl`](lexui/apps/lexui_taskman.lxl) — Thin Linux executable entrypoint.

Run the full test suite under `LXL_CHECK=1`:

```sh
./lexui/tools/build.sh
LXL_CHECK=1 ./lexui/out/taskman_state_test
LXL_CHECK=1 ./lexui/out/taskman_linux_test
LXL_CHECK=1 ./lexui/out/taskman_net_test
LXL_CHECK=1 ./lexui/out/taskman_systemd_test
LXL_CHECK=1 ./lexui/out/taskman_ui_headless
LXL_CHECK=1 ./lexui/out/web_frame_headless
python3 lexui/tests/test_web_http3.py
```
