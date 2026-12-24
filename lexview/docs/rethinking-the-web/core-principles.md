# LexView Architectural Principles & Red Lines

> *"Perfection is achieved, not when there is nothing more to add, but when there is nothing left to take away."* — Antoine de Saint-Exupéry

The legacy web did not grow to 40+ million lines of browser code because engineers were careless; it grew because every convenient feature request was accepted into one shared global namespace without negative constraints.

This document defines the **seven core principles and non-negotiable red lines** governing `LexView`, `LexShell`, `LexDoc`, and `.lexw` widgets. Any proposed tag, attribute, or protocol extension that crosses one of these lines belongs outside the compositor kernel.

---

## 1. One Protocol, One Job (Strict Separation of Concerns)

Spatial application chrome, narrative reading prose, real-time media tracks, and local client compute have fundamentally different physics. Merging them into a single grammar forces every layout pass to pay for the worst-case interactions of all four.

* **The Principle:** Run entirely over standard **`https://`** (HTTP/3 preferred, HTTP/2 fallback) using HTTP **`Content-Type`** and **`Accept`** negotiation—never custom URI schemes (`lex://`, `ui://`, `doc://`, `pkg://`) that break firewalls, CDNs, reverse proxies, and hyperlink interop. Keep `LexShell` (`application/lex-shell`, `text/lex-shell`, `application/lex-patch`), `LexDoc` (`text/lex-doc`, `application/lex-doc`), `Media` (`video/*`, `audio/*`, `application/moq-track`), and `.lexw` compute widgets (`application/lex-widget` + `integrity="sha256-..."`) strictly separate in parser, memory representation, and styling rules—meeting exclusively across compositor-managed rectangular `<Mount>` / `![embed]` slots.
* **Standard `text/html` Handoff:** On top-level navigation, `LexView` sends `Accept: application/lex-shell, text/lex-doc;q=0.9, */*;q=0.1`. If an origin responds with `Content-Type: text/html` (or `application/xhtml+xml`), `LexView` aborts reading the stream body and delegates the `https://` URL immediately to the host OS default browser (or an optional isolated `LexWeb` tab). Sub-mount slots may enforce strict protocol expectations (`expect="doc"`) so untrusted slots reject any non-`text/lex-doc` response.
* **SSE-Style Live Push Over Open `GET` Streams (No WebSockets):** Downstream server push uses long-lived HTTP/2 & HTTP/3 `GET` response bodies (`MOUNT_SNAPSHOT 0x10`, `PATCH_TREE 0x11`, `HEARTBEAT 0x00`, `STREAM_DONE 0x0F`, automatic `Lex-Resume-Epoch` reconnect with exponential backoff + jitter, and `fetch()` `ReadableStream` in the WASM shim)—never WebSockets—while upstream actions use normal `POST`/`GET` requests multiplexed over the same connection.
* **Red Lines We Do Not Cross:**
  * `LexDoc` **does not** accept spatial UI containers, pixel padding overrides, or arbitrary background boxes (`Row`, `Col`, `pad`, `bg`).
  * `LexShell` **does not** implement flowing multi-paragraph inline prose mechanics (CSS-style `float` text wrapping, margin collapsing, or baseline-entangled block layouts).
  * Neither parser imports the other's AST; visual nesting works strictly by reserving an aspect-locked or sized rectangle and delegating that scissor region to the host compositor.

---

## 2. Linear `O(N)` Determinism (Microsecond Layout Passes)

A layout engine should run as a small, predictable sequence of linear sweeps over flat contiguous arrays—fast enough to solve thousands of nodes in tens of microseconds on a single CPU core.

* **The Principle:** Every `LexShell` frame resolves in a bounded 3-pass sweep (bottom-up intrinsic widths, top-down width distribution, bottom-up wrapped heights + top-down screen positions), plus an isolated range sweep for open `<Popover>` subtrees.
* **Red Lines We Do Not Cross:**
  * **No circular parent-child sizing dependencies:** When a container axis is set to `fit`, direct children on that axis cannot resolve `grow` or `%` against it (degrading deterministically to `fit`).
  * **No global selector matching:** Styling resolves in `O(1)` via indexed `<Theme>` tokens on the node—no `O(nodes × rules)` CSS selector engines and no upward tree invalidation (such as CSS `:has()`).
  * **Site Brand `<Theme>` & Declarative `<Font>` (With User-Agent Override):** Alongside built-in default palettes (`slate`, `obsidian`, `nordic`, `sepia`), a `<Shell>` may declare one or more custom `<Theme name="..." scheme="light|dark" bg="#..." surface="#..." text="#..." accent="#..." />` palettes (locking to a single brand look or offering a curated light/dark pair resolved via `theme="auto"`) and declarative `.woff2` `<Font role="display|body|serif|mono" name="..." src="..." integrity="sha256-..." />` declarations fetched with zero ambient cookies and zero local-font fingerprinting. Brand palettes propagate automatically to `.lexw` widgets; users retain host-level text scale (`A−`/`A+`) and an explicit optional Reader / High-Contrast accessibility override.
  * **No physical directional hardcoding:** Layout coordinates are strictly logical (`start` / `end`), enabling automatic Right-to-Left (RTL) mirroring in the final positioning pass without duplicate rulesets.

---

## 3. Declarative Finite State Only (Zero Scripting in Markup)

The fastest way to accidentally build a slow, insecure scripting language is to allow "just a few expressions" (`if="{count > 0 && role != 'guest'}"`) inside XML or prose attributes.

* **The Principle:** `LexShell` and `LexDoc` are pure, non-Turing-complete data streams. Markup attributes may only reference flat `<Param>` keys, toggle boolean flags, interpolate scoped form/input values into URI templates, or emit typed signals.
* **Red Lines We Do Not Cross:**
  * **No expression evaluator, arithmetic, branching `<Switch>` logic, or inline scripting DSL inside `LexShell` or `LexDoc`.**
  * When an interface genuinely needs client-side loops, formula evaluation, or custom state machines, it drops cleanly into a **precompiled, sandboxed `.lexw` WebAssembly (`wasm32`) widget**—not half-baked script strings hidden in markup attributes and not raw client-side JavaScript. Keeping `.lexw` as a language-neutral `wasm32` binary ABI (authorable in Lexell, Rust, Zig, C, AssemblyScript, etc.) ensures native `LexView` clients never have to embed a JavaScript engine, JIT, or GC, while guaranteeing hardware-level memory isolation and zero-copy 120 Hz rendering.

---

## 4. Parnas Information Hiding (Modules Are Black Boxes)

Large applications rot when every component's internal structure is public by default (the flaw of the global HTML DOM and global CSS classes).

* **The Principle:** Every `<Module>`, `<Def>`, and `.lexw` package encapsulates its internal nodes and widget keys behind a narrow, explicit boundary signature (`imports` parameters down, semantic `exports` signals up, and optional `form_value` participation).
* **Red Lines We Do Not Cross:**
  * **No global `#id` namespace:** Internal keys are cryptographically salted by their private `ModuleScopeId` at decode time; a stream patch or popover anchor cannot address a node inside a sibling or child module.
  * **No cross-boundary style overrides:** A parent shell controls the outer bounding `<Viewport>` allocated to a mounted module, and provides the ambient `<Theme>` token table, but cannot pierce a module boundary to alter internal padding, structure, or child widgets.

---

## 5. Zero Ambient Authority (Capability-Based Security)

Web security became an arms race of bolt-on headers (CORS, CSP, CSRF tokens, `SameSite` flags) because browsers granted scripts and cross-origin requests ambient authority by default.

* **The Principle:** Every sensitive resource—authenticated streams, camera/microphone capture, clipboard write, local offline storage, and screen overlays—requires an explicit, revocable capability handle managed by the compositor host.
* **Red Lines We Do Not Cross:**
  * **No ambient domain cookies (First-Party Origin Session Vault instead):** Banning ambient cross-origin cookies does **not** break first-party session continuity (such as persistent guest shopping baskets or multi-tab logins). The compositor maintains an **Origin Session Vault** that stores a scoped session capability handle per top-level origin (`https://shop.example`) and attaches it strictly to top-level QUIC streams initiated by that origin. It is never attached implicitly when third-party origins embed resources or trigger cross-origin sub-mounts—blocking classic CSRF and cross-site tracking while keeping persistent carts seamless.
  * **Delegated Checkout / 3D Secure Mounts:** Cross-origin payment or bank SCA challenges mount inside an opaque `<Viewport>` (`src="https://3ds.bank.example/..."`) and return a single typed completion signal (`on:verified`) to the parent `<Shell>` without redirect loops, popups, or merchant keystroke visibility.
  * **No untethered overlays or transparent click-throughs:** Cross-origin `<Mount>` slots are opaque scissor rectangles, unprivileged `<Popover>` overlays remain visually tethered to their anchor, and hardware capture switches (`<CaptureToggle>`) enforce mute at the host OS boundary.
  * **No ambient network or sibling read access for `.lexw` widgets:** Third-party UI packages run as pure visual/input transducers with zero ambient `fetch`, filesystem, or raw socket authority. For continuous 30–60 Hz multiplayer canvases (whiteboards, Figma/CAD), the parent `LexShell` may explicitly grant a scoped HTTP/3 `WebTransport` channel (`<Widget channel:sync="https://..." />`) exposed strictly as an opaque integer descriptor (`host_chan_send_datagram` for RFC 9297 presence, `host_chan_write_stream` for CRDT/stroke deltas, with transparent HTTP/2 Extended `CONNECT` fallback when UDP/443 is blocked—never WebSockets, never raw URLs).

---

## 6. The Bedrock Test (Grow via `.lexw` Userland, Freeze the Kernel)

If you bake date pickers, rich-text editors, data grids, charts, and Kanban boards into the browser binary, the engine bloats endlessly—and still frustrates developers the moment they need a fiscal-quarter picker or a custom candlestick chart.

* **The Principle:** A primitive enters the `LexView` compositor kernel **only** if userland components cannot implement it safely or at native refresh rates on their own. Everything else is built out of `<Def>` templates or cached, content-addressed `.lexw` packages using the compositor's narrow host ABI.
* **Red Lines We Do Not Cross (Kernel vs. Userland Audit):**

| Kept in the Compositor Kernel (Irreducible Bedrock) | Kept OUT of the Kernel (Built as `<Def>` or `.lexw` Packages) |
|---|---|
| **Spatial Containers:** `Row`, `Col`, `Stack`, `Grid` (explicit tracks), `Scroll`, `VirtualScroll` (windowed range emitter) | **High-Level Data Controls:** Full `<DataGrid>` (column pinning, multi-sort, cell editors), `<TreeTable>`, variable-height social feeds |
| **Visual & Input Atoms:** `Text` (BiDi/OpenType shaped runs + host locale format hint), `Input` (`TextBuffer` + OS IME), `<FileInput>` (host OS file-picker / drag-drop capability + EXIF privacy stripping), `<CaptureToggle>`, `Image`, `Vector`, `Popover`, `Mount` | **Rich & Specialized Editors:** `<RichEditor>` (block/prose WYSIWYG outputting `.lexd`), code editors (Monaco-style), `<DatePicker>`, `<ColorWheel>` |
| **Host Bridges:** QUIC stream mux, `epoch_seq` offline journal, `<Theme>` (built-in + site-declared light/dark tokens), `<Font>` (`.woff2` semantic roles `display`/`body`/`serif`/`mono` with zero cookies), host locale reader, `<Form>` value/dirty protocol, OS Accessibility tree | **Visualizations & Custom Canvases:** `<Chart>`, `<Sparkline>`, diagram renderers (Mermaid-style), spreadsheets, whiteboards, CAD viewports |
| **Self-Contained `LexDoc` Stream:** Headings, paragraphs, lists, tables, code/math blocks, `<Aside>`, `<Footnote>`, continuous UTF-8 selection buffer | **Build-Time / Server Concerns:** Client-side `![include]` file transclusion waterfalls, pluralization DSLs, CMS admin workflows |

* **Resource & Stream Scheduling Boundary:**
  * **Red Line (No Network Micro-Management in Markup):** Ban `preload`, `loading="lazy"`, `fetchpriority`, `srcset`, `sizes`, `preconnect`, and `decoding` attributes from `LexShell` and `LexDoc`. Because deterministic layout resolves exact `(abs_x, abs_y, comp_w, comp_h)` geometry in microseconds *before* child assets are fetched, pixel sizing and bandwidth prioritization belong strictly to the client compositor.
  * **Permitted Lifecycle Policy (`defer`):** Allow a single declarative activation policy on `<Mount>` and `LexDoc` `![embed]` slots:
    * `defer="eager"` *(default for top-level `LexShell` panes)*: Opens the child stream immediately upon parent mount.
    * `defer="visible"` *(default for below-the-fold `LexDoc` embeds; opt-in for `LexShell` `<Mount>`)*: Defers opening the remote stream or booting a `.lexw` sandbox until the slot enters the compositor's visible scroll skirt, saving server compute and client memory.
    * `defer="click"`: Renders a lightweight placeholder/poster frame and boots the `.lexw` widget or media stream only upon explicit user activation.
* **Host `<FileInput>` Capability Rationale:** Userland `.lexw` modules must never hold ambient filesystem authority. Only a compositor-owned `<FileInput>` rectangle can accept OS file-picker selections or drag-and-drop payloads, strip EXIF/GPS metadata by default, and mint a scoped read-only stream/blob capability for the enclosing `<Form>` (or pass the buffer handle explicitly to a zero-network `.lexw` image cropper via `imports`).

---

## 7. Lossless Text / Binary Symmetry ("View Source" Survival)

Binary wire protocols keep parsing fast and battery usage low, yet opaque binary formats kill the open, inspectable, archivable spirit that made the early web great.

* **The Principle:** Every binary TLV frame in `LexShell` and `LexDoc` maps **1-to-1** to a canonical, human-readable text representation (`.lexsh` and `.lexd`), and raw `.lexd` prose files render directly without a mandatory compilation pipeline.
* **Red Lines We Do Not Cross:**
  * **No binary-only layout magic or hidden state blobs** that cannot be deterministically decompiled when a user, search indexer, archival crawler, or local AI agent inspects *View Source*.

---

## Summary: The 30,000-Line Litmus Test

Whenever a new feature is proposed for `LexView`, we ask three questions in order:
1. **Can the server resolve it before streaming** (like string pluralization or snippet inclusion)? *If yes, keep it on the server.*
2. **Can a `<Def>` template or zero-privilege `.lexw` package build it cleanly on top of our existing ~10 atoms and host IME/Vector/Form hooks** (like `<RichEditor>`, `<DatePicker>`, or `<DataGrid>`)? *If yes, keep it in userland.*
3. **Does adding it preserve `O(N)` single-sweep layout, zero markup scripting, and lossless View Source?** *Only if yes to all three may it enter the bedrock spec.*
