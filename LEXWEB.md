# LexWeb

**A fast, low-memory web browser written from scratch in Lexell — built to stay light on RAM, block trackers out of the box, and keep sites isolated.**

LexWeb is a clean-room desktop web browser built on [LexUI](LEXUI.md), with no Chromium, Gecko, or WebKit underneath. It focuses on everyday reading, news, documentation, and interactive sites while keeping memory usage low, idle battery drain at zero, and each website isolated in its own sandboxed process.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/lexweb/lexweb-guardian.png">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/lexweb/lexweb-benchbox.png">
  <img alt="LexWeb rendering live websites in Obsidian Glass dark theme and Nordic Paper light theme" src="lexell/docs/lexweb/lexweb-guardian.png">
</picture>

> **In active development.** LexWeb is a young, clean-room browser engine. Everyday reading, news, documentation, and many modern JavaScript sites work today, while video streaming (DRM/MSE) and some heavy web apps are still evolving; see [Current status & limitations](#current-status--limitations).

## What makes it different

- **Low memory by design.** Reading pages like Wikipedia, Hacker News, or documentation typically sit around **9–20 MiB** per tab, and even full news or social feeds use a fraction of mainstream browsers. The status bar shows both the active tab's memory and the **total memory across every LexWeb process** (`Tab` and `Total`), so nothing is hidden.
- **Automatic background memory savings.**
  - After 30 seconds unfocused, background tabs drop decoded images and trim unused heap memory while staying ready to resume.
  - Multiple tabs open to the **same website** share one worker process instead of duplicating everything.
  - When total tab memory crosses a configurable cap (default **256 MiB**) or a background tab sits idle for 3 minutes, LexWeb puts the oldest background tab to sleep (`[Z]`) and returns **100% of its RAM** to the operating system — then wakes it right back to your scroll position when you click it.
- **Zero-CPU background tabs & zero idle wakeups.** Ctrl+clicking bookmarks or links adds tabs to the tab bar immediately without spiking CPU or spawning extra processes until you switch to them. When a page is idle, LexWeb wakes the CPU **0 times per second**.
- **Sandboxed per-site tabs.** Each website runs in its own Linux-sandboxed worker process (Landlock + seccomp-BPF). A heavy or misbehaving tab will not freeze the toolbar or crash the rest of your tabs — just press `F5` or click **Reload**.
- **Built-in ad & tracker shield.** Common tracking scripts and pixels are blocked automatically with a live counter in the toolbar, with no extensions to install.
- **Familiar everyday controls.** Persistent bookmarks and history with instant address-bar autocomplete, per-tab zoom (`Ctrl++` / `Ctrl+-` / `Ctrl+0`), `Ctrl+Click` background tabs, 14 dark and light themes (`Obsidian Glass`, `Nordic Paper`, `Cupertino`, and more), and a pop-out **Inspect** window (`F12`) for Network, Console, Elements, and Performance.
- **Small native footprint.** The full browser suite (`lexweb-shell`, `lexweb-tab`, `lexweb-net`, `lexweb-media`, and `lexui-host`) compiles to **~20 MB** total on disk (with `61,017` core engine LOC in `lexweb/{shell,net,dom,css,js}/` plus the [LexJS](LEXJS.md) v3 JavaScript engine).

## Screenshots

All screenshots are live multi-process captures at `1280×800` showing the toolbar, bookmark bar, tracker shield, theme switcher, and live `Tab` / `Total` memory indicator in the status bar.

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

Typical measured figures on Linux x86-64 (live multi-process mode):

| Metric | Typical value |
|---|---:|
| Browser shell (`lexweb-shell`) | ~10–13 MiB |
| Shared network & cache broker (`lexweb-net`) | ~11–23 MiB |
| Lightweight content tab (Wikipedia, Hacker News, docs) | ~9–20 MiB |
| Rich news / social tab (Reddit, BBC News, The Guardian) | ~30–67 MiB |
| Sleeping background tab (`[Z]`, evicted under budget) | **0 MiB** |
| Default total tab memory cap (`--tab-ram-budget-mb`) | 256 MiB |
| Quiescent CPU wakeups when idle | **0.00 / sec** |
| Total compiled binary size (all 5 executables) | **~20 MB** |

## Web benchmarks (Speedometer 3.1)

LexWeb passes all **20/20** unmodified **Speedometer 3.1** workloads (`800×600` viewport, real HTML5 parse → incremental CSS cascade → cached subtree layout → LexUI display-list emit + [LexJS](LEXJS.md) v3 two-tier JIT, 3-iteration median on AMD Ryzen 7 8745HS Linux `x86_64`, turbo boost enabled across all three browsers):

| Browser | Passing | Geomean (lower is better) | Score (higher is better) |
|---|---:|---:|---:|
| **LexWeb (LexJS v3 JIT)** | **20/20** | **106.74 ms** | **9.37** |
| Chromium (V8 `--jitless`) | 20/20 | 51.16 ms | 19.64 |
| Chromium (V8 full JIT) | 20/20 | 33.25 ms | 30.31 |

LexWeb runs at **2.09×** of Chromium with V8 `--jitless` overall (reaching **1.14×** on `Perf-Dashboard`, **1.43×** on `Charts-chartjs`, **1.44×** on `NewsSite-Next`, **1.63×** on `TodoMVC-jQuery`, and **1.84×** on `TodoMVC-Preact-Complex-DOM` and `Charts-observable-plot`).

<details>
<summary>Full 20-suite Speedometer 3.1 breakdown</summary>

| Suite | LexWeb Sync | LexWeb Async | LexWeb Total | Chromium V8 `--jitless` | Ratio vs `--jitless` | Chromium V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `TodoMVC-JavaScript-ES5` | 72.2 ms | 3.2 ms | **75.3 ms** | 32.8 ms | 2.30× | 27.4 ms |
| `TodoMVC-JavaScript-ES6-Webpack-Complex-DOM` | 89.7 ms | 12.6 ms | **102.3 ms** | 31.3 ms | 3.27× | 27.1 ms |
| `TodoMVC-WebComponents` | 26.1 ms | 4.7 ms | **30.8 ms** | 14.3 ms | 2.16× | 17.0 ms |
| `TodoMVC-React-Complex-DOM` | 152.1 ms | 11.4 ms | **163.5 ms** | 81.5 ms | 2.01× | 31.6 ms |
| `TodoMVC-React-Redux` | 198.3 ms | 3.0 ms | **201.2 ms** | 99.5 ms | 2.02× | 30.6 ms |
| `TodoMVC-Backbone` | 75.2 ms | 8.6 ms | **83.8 ms** | 28.2 ms | 2.97× | 23.3 ms |
| `TodoMVC-Angular-Complex-DOM` | 146.4 ms | 12.1 ms | **158.5 ms** | 80.0 ms | 1.98× | 27.3 ms |
| `TodoMVC-Vue` | 84.4 ms | 2.7 ms | **87.0 ms** | 29.3 ms | 2.97× | 19.0 ms |
| `TodoMVC-jQuery` | 218.3 ms | 7.4 ms | **225.7 ms** | 138.4 ms | 1.63× | 93.7 ms |
| `TodoMVC-Preact-Complex-DOM` | 13.9 ms | 7.2 ms | **21.1 ms** | 11.5 ms | 1.84× | 11.8 ms |
| `TodoMVC-Svelte-Complex-DOM` | 11.6 ms | 7.2 ms | **18.8 ms** | 9.7 ms | 1.94× | 10.0 ms |
| `TodoMVC-Lit-Complex-DOM` | 58.9 ms | 10.9 ms | **69.8 ms** | 15.2 ms | 4.59× | 14.4 ms |
| `NewsSite-Next` | 151.2 ms | 11.4 ms | **162.5 ms** | 113.1 ms | 1.44× | 81.4 ms |
| `NewsSite-Nuxt` | 218.3 ms | 14.4 ms | **232.7 ms** | 85.9 ms | 2.71× | 62.1 ms |
| `Editor-CodeMirror` | 61.8 ms | 13.2 ms | **75.0 ms** | 37.0 ms | 2.03× | 18.6 ms |
| `Editor-TipTap` | 192.0 ms | 5.4 ms | **197.3 ms** | 71.0 ms | 2.78× | 49.4 ms |
| `Charts-observable-plot` | 129.3 ms | 3.8 ms | **133.0 ms** | 72.2 ms | 1.84× | 41.4 ms |
| `Charts-chartjs` | 164.2 ms | 1.0 ms | **165.2 ms** | 115.7 ms | 1.43× | 75.0 ms |
| `React-Stockcharts-SVG` | 248.5 ms | 77.6 ms | **326.1 ms** | 154.1 ms | 2.12× | 70.9 ms |
| `Perf-Dashboard` | 158.8 ms | 3.3 ms | **162.1 ms** | 142.4 ms | 1.14× | 54.0 ms |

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

# Launch LexWeb (starts its own lexui-host, lexweb-net, and sandboxed tabs automatically)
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
  --in-process           Run single-process mode instead of multi-process
  --no-sandbox           Disable Landlock + seccomp-BPF sandbox on tab workers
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
- **Early security posture.** Tab workers run under Linux Landlock + seccomp-BPF and per-origin isolation, and the network broker enforces HTTPS/TLS 1.3, HSTS, CORS, CSP, and SameSite cookies, but LexWeb is an independent young browser and has not undergone a third-party security audit.

## More documentation

- [LexJS](LEXJS.md) — the clean-room pure-Lexell ES6–ES2023 JavaScript engine (`~43.5K` LOC, two-tier non-SSA `x86-64` JIT) powering LexWeb.
- [LexUI](LEXUI.md) — the native GPU display protocol and widget toolkit powering LexWeb.
- [LexDesk](LEXDESK.md) — native tiling desktop for LexKernel/LexOS.
- [Taskman](TASKMAN.md) — native Linux Task Manager rendered with LexUI.
- [LexTerm](LEXTERM.md) — GPU terminal emulator written in Lexell.
- [LexDB](LEXDB.md) — SQL database server written in Lexell.
