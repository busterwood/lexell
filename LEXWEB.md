# LexWeb

**A fast, low-memory web browser written from scratch in Lexell — built to stay light on RAM, block trackers out of the box, and keep sites isolated.**

LexWeb is a clean-room desktop web browser built on [LexUI](LEXUI.md), with no Chromium, Gecko, or WebKit underneath. It focuses on everyday reading, news, documentation, and interactive sites while keeping memory usage low, idle battery drain at zero, and each website isolated in its own sandboxed Cell.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/lexweb/lexweb-guardian.png">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/lexweb/lexweb-benchbox.png">
  <img alt="LexWeb rendering live websites in Obsidian Glass dark theme and Nordic Paper light theme" src="lexell/docs/lexweb/lexweb-guardian.png">
</picture>

> **In active development.** LexWeb is a young, clean-room browser engine. Everyday reading, news, documentation, and many modern JavaScript sites work today, while video streaming (DRM/MSE) and some heavy web apps are still evolving; see [Current status & limitations](#current-status--limitations).

## What makes it different

- **Low memory by design.** The browser runs as Cells inside one process: Cell 0 is the shell, one Cell is the shared network/cache broker, and each origin gets its own renderer Cell with a private, MPK-fenced heap. The status bar shows the active renderer Cell's mapped memory and the browser process total (`Tab` and `Total`), so nothing is hidden.
- **Automatic background memory savings.**
  - After 30 seconds unfocused, background tabs drop decoded images and trim unused heap memory while staying ready to resume.
  - Multiple tabs open to the **same website** share one renderer Cell instead of duplicating everything.
  - When total tab memory crosses a configurable cap (default **256 MiB**) or a background tab sits idle for 3 minutes, LexWeb puts the oldest background tab to sleep (`[Z]`) and reclaims its renderer Cell's heap — then wakes it right back to your scroll position when you click it.
- **Zero-CPU background tabs & zero idle wakeups.** Ctrl+clicking bookmarks or links adds tabs to the tab bar immediately without spiking CPU or starting a renderer Cell until you switch to them. When a page is idle, LexWeb wakes the CPU **0 times per second**.
- **Sandboxed per-site tabs.** Each origin runs in its own renderer Cell with a private MPK-keyed heap and a per-thread Landlock + seccomp-BPF sandbox. A faulting or misbehaving tab is contained as a `CellFault` and will not freeze the toolbar or crash the rest of your tabs — just press `F5` or click **Reload**.
- **Built-in ad & tracker shield.** Common tracking scripts and pixels are blocked automatically with a live counter in the toolbar, with no extensions to install.
- **Familiar everyday controls.** Persistent bookmarks and history with instant address-bar autocomplete, per-tab zoom (`Ctrl++` / `Ctrl+-` / `Ctrl+0`), `Ctrl+Click` background tabs, 14 dark and light themes (`Obsidian Glass`, `Nordic Paper`, `Cupertino`, and more), and a pop-out **Inspect** window (`F12`) for Network, Console, Elements, and Performance.
- **Small native footprint.** The full browser suite (`lexweb-shell`, `lexweb-tab`, `lexweb-net`, `lexweb-media`, and `lexui-host`) compiles to **~20 MB** total on disk (with `61,017` core engine LOC in `lexweb/{shell,net,dom,css,js}/` plus the [LexJS](LEXJS.md) v3 JavaScript engine). `lexweb-shell` now embeds the display host (`lexui-host`), broker and renderer Cells; the standalone `lexui-host`/`lexweb-net`/`lexweb-tab` binaries remain for `--socket` attachment, snapshot tooling, corpus replay and daemon tests.

## Screenshots

Screenshots show live captures at `1280×800` of the toolbar, bookmark bar, tracker shield, theme switcher, and live `Tab` / `Total` memory indicator in the status bar (taken before the Cell migration; the visual UI is unchanged).

### News & editorial pages (`The Guardian`, Obsidian Glass)

Custom web fonts, multi-column news layouts, hero photography, and built-in tracker blocking (`Blocked: 1`):

![LexWeb rendering The Guardian UK in Obsidian Glass dark theme](lexell/docs/lexweb/lexweb-guardian.png)

### Technical documentation (`BenchBox`, Nordic Paper light theme)

Modern CSS cascade layers, custom typography, breadcrumbs, and collapsible sidebar sections at **16.7 MiB** tab RSS (**43.2 MiB** total):

![LexWeb rendering BenchBox TPC-DS documentation in Nordic Paper light theme](lexell/docs/lexweb/lexweb-benchbox.png)

### Interactive feeds (`Reddit`, Obsidian Glass)

Three-column Web Components layout with Shadow DOM styling, live media, and infinite-scroll feed loading at **37.7 MiB** tab RSS (**76.0 MiB** total):

![LexWeb rendering Reddit in Obsidian Glass dark theme](lexell/docs/lexweb/lexweb-reddit.png)

### Everyday reading (`Wikipedia`, Nordic Paper light theme)

Fast, distraction-free reading with table-of-contents navigation and crisp typography at **19.6 MiB** tab RSS (**48.3 MiB** total):

![LexWeb rendering Wikipedia article on Niklaus Wirth in Nordic Paper light theme](lexell/docs/lexweb/lexweb-wikipedia.png)

## Memory & footprint

The browser is one process containing Cells (Cell 0 shell + one embedded `lexui-host` display
host Cell + one broker Cell + up to 29 per-origin renderer Cells; `--socket PATH` can still
attach an external host). Cells have private heaps, so the status bar reports the active
renderer Cell's mapped heap as `Tab` and the browser process RSS as `Total`.

| Metric | Value |
|---|---:|
| Browser process (shell + broker + renderer Cells) | one address space; ~11 MiB total RSS for a headless Wikipedia WARC run (`LXL_CHECK=1`) |
| Renderer Cell | private MPK-keyed heap; same-origin tabs share one Cell |
| Cell slots | 32 total (Cell 0 + host + broker + up to 29 origin Cells) |
| Sleeping background tab (`[Z]`, evicted under budget) | **0 MiB** tab heap (its Cell is reclaimed) |
| Default total tab memory cap (`--tab-ram-budget-mb`) | 256 MiB |
| Quiescent CPU wakeups when idle | **0.00 / sec** |
| Total compiled binary size (all 5 executables) | **~20 MB** |

## Web benchmarks (Speedometer 3.1)

LexWeb passes all **20/20** unmodified **Speedometer 3.1** workloads (`800×600` viewport, real HTML5 parse → incremental CSS cascade → cached subtree layout → LexUI display-list emit + [LexJS](LEXJS.md) two-tier JIT, 3-iteration median on AMD Ryzen 7 8745HS Linux `x86_64` at a **fixed 3.8 GHz clock (`cpu-boost off`)**, measured back-to-back against Chromium `159.0.8154.112` headless):

| Browser | Passing | Mode | Geomean (lower is better) | Score (higher is better) |
|---|---:|---|---:|---:|
| **LexWeb (LexJS JIT)** | **20/20** | Cold subprocess per iteration | **154.84 ms** | **6.46** |
| Chromium 159 (V8 full JIT) | 20/20 | Warm multi-iteration tab | 37.32 ms | 27.06 |

*(With turbo boost enabled, the same cold-per-iteration LexWeb run scores **8.40** / `119.02 ms` geomean.)*

LexWeb's current harness spawns a brand-new cold worker process per iteration (empty JIT code cache on every iteration), whereas Chromium keeps V8 warm across iterations (`2.20×–2.46×` behind Chromium on `TodoMVC-WebComponents`, `TodoMVC-Preact-Complex-DOM`, `TodoMVC-Svelte-Complex-DOM`, and `NewsSite-Next`, and `2.93×–3.21×` on `TodoMVC-jQuery`, `Charts-chartjs`, and `TodoMVC-JavaScript-ES5`).

<details>
<summary>Full 20-suite Speedometer 3.1 breakdown (fixed 3.8 GHz)</summary>

| Suite | LexWeb Sync | LexWeb Async | LexWeb Total (cold) | Chromium V8 JIT (med) | Chromium V8 (iter 0) | Ratio vs Chromium |
|---|---:|---:|---:|---:|---:|---:|
| `TodoMVC-JavaScript-ES5` | 89.8 ms | 6.1 ms | **95.9 ms** | 29.9 ms | 47.1 ms | 3.21× |
| `TodoMVC-JavaScript-ES6-Webpack-Complex-DOM` | 117.0 ms | 15.1 ms | **132.1 ms** | 35.6 ms | 36.9 ms | 3.71× |
| `TodoMVC-WebComponents` | 35.0 ms | 5.9 ms | **40.9 ms** | 18.6 ms | 19.2 ms | 2.20× |
| `TodoMVC-React-Complex-DOM` | 283.9 ms | 11.1 ms | **295.0 ms** | 32.0 ms | 42.5 ms | 9.22× |
| `TodoMVC-React-Redux` | 377.0 ms | 3.8 ms | **380.8 ms** | 33.3 ms | 45.9 ms | 11.44× |
| `TodoMVC-Backbone` | 106.6 ms | 12.4 ms | **119.1 ms** | 23.2 ms | 32.4 ms | 5.13× |
| `TodoMVC-Angular-Complex-DOM` | 200.6 ms | 10.9 ms | **211.4 ms** | 32.4 ms | 41.9 ms | 6.53× |
| `TodoMVC-Vue` | 129.5 ms | 3.3 ms | **132.8 ms** | 19.7 ms | 24.8 ms | 6.74× |
| `TodoMVC-jQuery` | 279.2 ms | 9.9 ms | **289.1 ms** | 98.8 ms | 119.8 ms | 2.93× |
| `TodoMVC-Preact-Complex-DOM` | 19.0 ms | 9.0 ms | **28.0 ms** | 11.9 ms | 11.9 ms | 2.35× |
| `TodoMVC-Svelte-Complex-DOM` | 17.6 ms | 8.9 ms | **26.5 ms** | 11.0 ms | 12.1 ms | 2.41× |
| `TodoMVC-Lit-Complex-DOM` | 81.6 ms | 13.8 ms | **95.4 ms** | 16.6 ms | 17.6 ms | 5.75× |
| `NewsSite-Next` | 211.3 ms | 13.6 ms | **224.9 ms** | 91.4 ms | 91.4 ms | 2.46× |
| `NewsSite-Nuxt` | 286.9 ms | 18.0 ms | **304.9 ms** | 68.8 ms | 68.8 ms | 4.43× |
| `Editor-CodeMirror` | 122.9 ms | 28.2 ms | **151.0 ms** | 22.6 ms | 37.8 ms | 6.68× |
| `Editor-TipTap` | 251.2 ms | 6.4 ms | **257.7 ms** | 56.7 ms | 73.9 ms | 4.54× |
| `Charts-observable-plot` | 184.0 ms | 4.4 ms | **188.3 ms** | 43.3 ms | 53.4 ms | 4.35× |
| `Charts-chartjs` | 262.8 ms | 1.9 ms | **264.8 ms** | 85.8 ms | 106.5 ms | 3.09× |
| `React-Stockcharts-SVG` | 366.9 ms | 135.1 ms | **501.9 ms** | 80.2 ms | 95.0 ms | 6.26× |
| `Perf-Dashboard` | 230.9 ms | 4.8 ms | **235.6 ms** | 62.8 ms | 66.3 ms | 3.75× |

</details>

```sh
# Reproduce Speedometer 3.1 locally
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexweb/benchmarks/run_speedometer3.lxl -O -o lexweb/out/bench-speedometer3
./lexweb/out/bench-speedometer3 --iters 3
```

## Build and run

From the repository root:

```sh
# Build all LexWeb binaries (-O) into lexweb/out/
./lexweb/tools/build.sh

# Launch LexWeb (runs the display host, shell, broker and per-origin tabs as Cells)
./lexweb/out/lexweb-shell https://en.wikipedia.org/wiki/Niklaus_Wirth
```

Common options:

```sh
./lexweb/out/lexweb-shell --theme nordic-paper https://benchbox.dev/docs/benchmarks/tpc-ds.html
./lexweb/out/lexweb-shell --ephemeral https://news.ycombinator.com     # private in-memory session
./lexweb/out/lexweb-shell --tab-ram-budget-mb 128                      # stricter 128 MiB tab cap (0 = off)
./lexweb/out/lexweb-shell --offline --warc path/to/site.warc           # browse an offline WARC archive
```

### CLI options

```text
Usage: lexweb [options] [URL]
  --socket PATH          Connect to an existing lexui-host socket
  --url URL              Initial URL to open (http://, https://, warc://<slug>, about:blank)
  --warc FILE            Load an ISO 28500 WARC/1.1 archive into the initial tab
  --corpus-dir DIR       Directory for warc://<slug> lookup (default: lexweb/corpus/warc)
  --db PATH              SQLite profile DB path (default: $HOME/.local/share/lexweb/profile.db)
  --ephemeral            Use in-memory profile DB (do not persist history/cookies)
  --theme SLUG           Initial LexUI theme (obsidian, nordic-paper, cupertino, ...)
  --offline              Disable live network fetches (WARC/cache only)
  --in-process           Run the single-Cell in-process mode (default: cells)
  --no-sandbox           Disable the per-thread Landlock + seccomp-BPF sandbox on renderer Cells
  --tab-ram-budget-mb N  Max aggregate tab RSS in MiB before sleeping background tabs (default: 256, 0=off)
  --headless             Render initial page headlessly, print summary, and exit
  -h, --help             Show this help message
```

## Keyboard & mouse shortcuts

| Shortcut | Action |
|---|---|
| `Ctrl+T` | Open a new tab |
| `Ctrl+W` | Close the current tab |
| `Ctrl+L` | Focus the address bar (press `Enter` to navigate and return focus to the page) |
| `Ctrl+R` or `F5` | Reload the current tab |
| `Alt+←` / `Alt+→` | Go back / forward in tab history |
| `Ctrl++` / `Ctrl+=` | Zoom in (per tab, up to 300%) |
| `Ctrl+-` | Zoom out (per tab, down to 50%) |
| `Ctrl+0` | Reset zoom to 100% |
| `Ctrl+Click` or Middle-click | Open a link or bookmark in a deferred background tab |
| `Ctrl+Shift+Click` | Open a bookmark immediately in a new foreground tab |
| `F12` or `Ctrl+Shift+I` | Toggle the pop-out **Inspect** DevTools window |

## Current status & limitations

- **Linux x86-64 desktop.** LexWeb currently targets Linux x86-64 via LexUI (`Wayland`/`X11`).
- **Media & video.** Static images (PNG, JPEG, WebP, SVG, BMP, QOI) and web fonts (TTF, WOFF, WOFF2) are built in; streaming video/audio playback (MSE/EME/DRM) and WebRTC are not yet implemented.
- **Complex web apps.** Many modern JavaScript sites (including React/Preact/Lit/Web Components pages, GitHub, Reddit, The Guardian, BBC News, MDN, Wikipedia, and Hacker News) render and run interactively, though very large single-page web apps, browser extensions, and rich WYSIWYG editors may still hit unimplemented Web APIs.
- **Early security posture.** Renderer Cells run with MPK-keyed private heaps plus a per-thread Linux Landlock + seccomp-BPF sandbox and per-origin isolation, and the broker Cell enforces HTTPS/TLS 1.3, HSTS, CORS, CSP, and SameSite cookies, but LexWeb is an independent young browser and has not undergone a third-party security audit.
- **Cell architecture.** The display host (`lexui-host`), shell, broker and renderer tabs are Cells in one process. The standalone `lexui-host`, `lexweb-tab` and `lexweb-net` binaries remain for `--socket` mode, snapshot tooling, corpus replay and daemon tests. See [lexell/design/lexweb-cells.md](lexell/design/lexweb-cells.md).

## More documentation

- [LexJS](LEXJS.md) — the clean-room pure-Lexell ES6–ES2023 JavaScript engine (`~43.5K` LOC, two-tier non-SSA `x86-64` JIT) powering LexWeb.
- [design/lexweb-cells.md](lexell/design/lexweb-cells.md) — the cell-based browser architecture, runtime per-Cell storage, and migration notes.
- [LexUI](LEXUI.md) — the native GPU display protocol and widget toolkit powering LexWeb.
- [LexDesk](LEXDESK.md) — native tiling desktop for LexKernel/LexOS.
- [Taskman](TASKMAN.md) — native Linux Task Manager rendered with LexUI.
- [LexTerm](LEXTERM.md) — GPU terminal emulator written in Lexell.
- [LexDB](LEXDB.md) — SQL database server written in Lexell.
