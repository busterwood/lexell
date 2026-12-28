# LexView

**A minimal networked surface compositor and ~59 KiB gzipped WebAssembly + WebGL2 shim — rethinking the web around three clean contracts instead of HTML, CSS, and a global mutable DOM.**

LexView explores what happens when you keep everything the original web got right — **standard `https://` URLs, zero-install delivery, hyperlinking, and strict sandboxing** — while separating the three jobs that modern browsers tangle into 40+ million lines of code:

- **`LexShell` (`application/lex-shell`, `text/lex-shell`):** Spatial application workspaces, toolbars, forms, popovers, and windowed lists using **four deterministic sizing primitives** (`fixed`, `fit`, `grow`, `%`), logical `start`/`end` coordinates (automatic Right-to-Left mirroring), Parnas-isolated `<Module>` scopes, reusable `<Def>` templates, and zero scripting in markup.
- **`LexDoc` (`text/lex-doc`, `application/lex-doc`):** Zero-build semantic prose for articles, documentation, wikis, and untrusted user content (such as email bodies or marketplace seller descriptions). The human reader controls typography, scale, and palette, while responsive `aside` blocks flow into a right margin rail on desktop and stack inline on phones.
- **`Media` & `.lexw` Widgets (`video/*`, `application/lex-widget`):** Hardware-decoded media and precompiled, language-neutral `wasm32` compute widgets (authorable in Lexell, Rust, Zig, C, AssemblyScript, etc.—not raw JavaScript, so native clients never ship a JS engine or fight ambient JS authority) mounted inside aspect-locked, compositor-managed scissor rectangles with `integrity="sha256-..."` verification and zero layout shift.

> **In active development.** The core LexView engine (`lexview/engine/`) is written in pure Lexell, compiled directly to freestanding `wasm32` via `lxlc --wasm --emit-c` + `clang --target=wasm32 -nostdlib -Oz`, and paired with a thin WebGL2 SDF host (`lexview/web/`).

[Architecture & Red Lines](#architecture--core-principles) · [Browser WASM Shim](#the-webassembly--webgl2-shim) · [Bundle Sizes](#bundle-sizes) · [Build & Run](#build-and-run-locally) · [Documents & Specs](#documentation)

---

## Screenshots

All screenshots below are rendered live inside WebGL2 by `lexview.wasm` (compiled from Lexell) with zero HTML/DOM layout inside the surface.

### 3-Pane Mail Workspace (`LexShell` + strict `expect="doc"` `LexDoc` Reader)

Persistent top chrome, live search `<Popover>`, Parnas-isolated `folders` and `threads` `<Module>` streams, logical `border_end` / `resize="end(260..520)"` (with instant one-click LTR/RTL mirroring), and a script-free `LexDoc` message reader:

![LexView Mail Workspace rendered in WebGL2 from lexview.wasm](lexview/docs/screenshots/lexview-mail-desktop.png)

### Zero-Build `LexDoc` + Live Zero-Network `.lexw` Compute Widget

*The CAP Theorem* rendered directly from `.lexd` prose (YAML frontmatter, responsive margin-rail `AT A GLANCE`, math block, and a **real zero-network `.lexw` WASM partition simulator** compiled from [cap_partition.lxl](lexview/widgets/cap_partition.lxl) running inside the `16:5` slot, plus a `defer="click"` `16:9` media slot below):

![LexView CAP Theorem LexDoc with live zero-network .lexw simulator](lexview/docs/screenshots/lexview-cap-sandbox.png)

### Split-Pane Live Playground & Lossless Binary TLV Inspector

Edit `.lexsh` or `.lexd` live at sub-millisecond layout latency (testing zero-CLS `<Image aspect="16:9">`, host `<FileInput>`, `<Def>` templates, and Red Line #6 rejection of legacy `loading="lazy"`/`preload` hints), or open **View Source / Binary TLV Inspector** to verify 1-to-1 lossless `encode → decode → encode` symmetry:

![LexView split-pane Playground rendering Marketplace listing](lexview/docs/screenshots/lexview-playground.png)

![LexView View Source and Binary TLV Inspector](lexview/docs/screenshots/lexview-tlv-inspector.png)

### Mobile Responsive Layout

Touch drag-to-scroll with momentum, compact master-detail Mail panes (`Folders | Threads | Message`), inline `LexDoc` asides, and an adaptive compact `.lexw` simulator layout:

<img alt="LexView CAP Theorem and .lexw simulator on mobile 390x844" src="lexview/docs/screenshots/lexview-mobile-cap.png" width="320">

---

## Architecture & Core Principles

LexView is governed by seven non-negotiable red lines documented in [core-principles.md](lexview/docs/rethinking-the-web/core-principles.md) and codified on the wire in [protocol-spec.md](lexview/docs/protocol-spec.md):

1. **One Protocol, One Job — Over Standard `https://`:** Zero custom URI schemes (`lex://`, `ui://`, `doc://`, `pkg://` are retired). Protocol dispatch uses standard HTTP `Content-Type` (`application/lex-shell`, `text/lex-shell`, `application/lex-patch`, `text/lex-doc`, `application/lex-widget`, `video/*`, `application/moq-track`) and `Accept` negotiation, with immediate `text/html` handoff to the host browser and strict `expect="doc|shell|media"` slot enforcement.
2. **Linear `O(N)` Determinism:** Single-sweep layout over flat contiguous arrays (`HotLayoutArena`), logical `start`/`end` coordinates for automatic RTL mirroring, `O(1)` indexed `<Theme>` tokens (built-in or site-declared `scheme="light|dark"` brand palettes), and declarative `.woff2` `<Font role="display|body|serif|mono">` typography with zero CSS `@font-face` bloat.
3. **Declarative Finite State Only:** Zero client scripting or expression evaluators inside `.lexsh` or `.lexd`. Attributes bind strictly to flat `<Param>` keys and typed actions.
4. **Parnas Information Hiding:** Every `<Mount module="...">` salts its internal `#id` namespace by a private `ModuleScopeId`; parent patches cannot pierce child modules.
5. **Zero Ambient Authority:** First-party continuity uses a scoped **Origin Session Vault** (never ambient cross-origin cookies). `.lexw` widgets have zero network or filesystem imports by default; multiplayer canvases opt into parent-bound HTTP/3 `WebTransport` integer handles (`host_chan_send_datagram` / `host_chan_write_stream`), and file uploads use the host-owned `<FileInput>` capability atom (`OP_LEAF_FILE_INPUT 0x25`) with default EXIF/GPS stripping.
6. **The Bedrock Test & Compositor Frustum Scheduling:** Legacy network hints (`preload`, `loading="lazy"`, `fetchpriority`, `srcset`, `sizes`, `preconnect`, `decoding`) are banned from markup. Because layout solves exact `(x, y, w, h)` in microseconds *before* fetching assets, the post-layout **Frustum Scheduler** (`scheduler.lxl`) prioritizes visible images at exact target DPI (`req_w = ceil(comp_w * dpr)`), manages `defer="eager|visible|click"` in a cold slot table, cancels far off-screen fetches, and uses native SSE-style open-`GET` streams (`fetch()` `ReadableStream`, zero WebSockets) for live updates.
7. **Lossless Text / Binary Symmetry:** Every binary TLV opcode (`0x23 OP_LEAF_MOUNT`, `0x24 OP_LEAF_IMAGE`, `0x25 OP_LEAF_FILE_INPUT`, `0x27 OP_DECL_THEME`, `0x28 OP_DECL_FONT`, `0x39 ATTR_ACTION + NO_PREFETCH`) round-trips 1-to-1 with canonical `.lexsh` text.

---

## The WebAssembly + WebGL2 Shim

To enable immediate adoption in Chrome, Safari, and Firefox at the exact same `https://` URL as a future native client, `lxlc` gained a freestanding **`--wasm`** target ([lexell/compiler/wasm.lxl](lexell/compiler/wasm.lxl)) compiling Lexell IR to zero-libc C11 + `clang --target=wasm32 -nostdlib -Oz`:

```mermaid
flowchart LR
    lxl["LexView Engine (.lxl)<br/>lexsh · lexd · layout · tlv · scheduler"] -->|"lxlc --wasm --emit-c<br/>+ clang --target=wasm32 -Oz"| wasm["lexview.wasm<br/>(217.1 KiB raw / 82.3 KiB gz)"]
    wasm -->|"Zero-copy linear memory<br/>SDF Quads + Text Runs + SlotRects"| host["Thin WebGL2 Host (11.5 KiB gz)<br/>Instanced SDF + Pixel-Snapped Atlas + IME"]
    wsrc["cap_partition.lxl"] -->|"lxlc --wasm"| lexw["cap-partition.lexw.wasm<br/>(18.1 KiB raw / 7.3 KiB gz)<br/>2 imports only: trap + measure_text"]
    lexw -->|"Fenced aspect-locked SlotRect"| host
```

- **Linear-memory Wasm 2.0 (no WasmGC):** Lexell's ownership and borrow checking already free memory deterministically without a tracing GC, enabling zero-copy `Float32Array` uploads straight from `WebAssembly.Memory` to WebGL2 with **0 bytes of heap drift** verified over 250 consecutive render frames.
- **Pixel-snapped WebGL2 text:** Text runs rasterize on demand at native `devicePixelRatio` into a shelf-packed WebGL2 texture atlas sampled with `gl.NEAREST` at snapped physical pixels (`Math.round((x - pad) * dpr) / dpr`) plus luminance-aware stem contrast — keeping the `.wasm` free of bundled fonts while staying razor-sharp at 1× and Retina DPI.

---

## Bundle Sizes

Measured from `lexview/tools/build_wasm.sh` (`clang --target=wasm32 -nostdlib -Oz -Wl,--no-entry -Wl,--gc-sections`):

| Artifact | Raw | `gzip -9` | Role |
|---|---:|---:|---|
| `lexview.wasm` | 222,308 B (217.1 KiB) | **84,295 B (82.3 KiB)** | Full `LexShell` + `LexDoc` + `O(N)` layout + GPU Charts/Sparklines + RTL + Keyboard Nav + TLV + Frustum Scheduler |
| `lexview-host.js` | 42,760 B (41.8 KiB) | **11,779 B (11.5 KiB)** | WebGL2 SDF quad pass, pixel-snapped text atlas, IME, keyboard & slot compositor |
| `lexw-runner.js` | 83,985 B (82.0 KiB) | **22,860 B (22.3 KiB)** | Zero-network `.lexw` sandbox runner |
| `cap-partition.lexw.wasm` | 18,505 B (18.1 KiB) | **7,485 B (7.3 KiB)** | Standalone Lexell `.lexw` CAP Partition Simulator (2 imports only) |
| **Core Runtime Total** (`wasm` + `host` + `runner`) | **340.9 KiB** | **116.1 KiB** | Well under the ~150 KB gzip adoption-bridge target |

---

## Build and Run Locally

Requires `gcc` (to bootstrap `lxlc`), `clang` with `wasm32` target + `wasm-ld` (standard on Linux LLVM/Clang), and `node` (for automated test suites).

```sh
# 1. Build the self-hosted Lexell compiler (includes --wasm)
lexell/compiler/build.sh

# 2. Build lexview.wasm and the zero-network .lexw CAP simulator widget
lexview/tools/build_wasm.sh lexview/engine/main.lxl -o lexview/web/lexview.wasm
lexview/tools/build_wasm.sh lexview/widgets/cap_partition.lxl -o lexview/web/widgets/cap-partition.lexw.wasm

# 3. Run all four automated Node test suites (26 tests total)
lexview/tools/build_wasm.sh lexview/wasm_smoke/smoke.lxl
node lexview/wasm_smoke/test_smoke.mjs
node lexview/tests/test_stage1.mjs
node lexview/tests/test_stage2.mjs
node lexview/tests/test_stage3.mjs

# 4. Serve the interactive WebGL2 demo & Playground locally
python3 -m http.server 8080 --directory lexview/web
# Open http://localhost:8080/
```

---

## Repository Layout

| Path | Contents |
|---|---|
| [lexell/compiler/wasm.lxl](lexell/compiler/wasm.lxl) | Freestanding `wasm32` C11 runtime, coalescing segregated free-list allocator, and JS/WASM import/export ABI |
| [lexview/engine/](lexview/engine/main.lxl) | `themes.lxl`, `lexsh.lxl`, `lexd.lxl`, `layout.lxl`, `scheduler.lxl`, `tlv.lxl`, and WASM Reactor entry `main.lxl` |
| [lexview/widgets/cap_partition.lxl](lexview/widgets/cap_partition.lxl) | Zero-network `.lexw` interactive CAP Theorem partition simulator |
| [lexview/web/](lexview/web/index.html) | WebGL2 SDF host (`lexview-host.js`), `.lexw` sandbox runner (`lexw-runner.js`), static `Content-Type` demo router (`demo-backend.js`), Playground + TLV Inspector (`index.html`), and `.lexsh`/`.lexd` demos |
| [lexview/tools/](lexview/tools/build_wasm.sh) | `build_wasm.sh` (`lxlc --wasm` -> `clang --target=wasm32`) and `stage_site_demo.sh` |
| [lexview/tests/](lexview/tests/test_stage3.mjs) | `test_stage1.mjs` (6 tests), `test_stage2.mjs` (8 tests), `test_stage3.mjs` (5 tests), plus `wasm_smoke/test_smoke.mjs` (7 tests) |

## Documentation

- [Rethinking the Web Beyond HTML, CSS, and the DOM](lexview/docs/rethinking-the-web/rethinking-the-web.md) — full architectural essay with SVG diagrams
- [LexView Architectural Principles & Red Lines](lexview/docs/rethinking-the-web/core-principles.md) — the 7 non-negotiable red lines and the 30,000-line kernel litmus test
- [Milestone 1 Protocol & Compositor Scheduling Spec](lexview/docs/protocol-spec.md) — HTTP `Content-Type` registry, TLV opcodes (`0x23`/`0x24`/`0x25`/`0x39`), Frustum Scheduler, SSE-style live `GET` push, and parent-bound `WebTransport` `.lexw` channels
- **[LexWatch Live Triage Console](LEXWATCH.md)** — real operational observability workspace built on [lexwatch.lexsh](lexview/web/demos/lexwatch.lexsh), [lexwatch.html](lexview/web/lexwatch.html), and live `.lexd` triage streams served by the native `lexwatch` collector
