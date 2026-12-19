# LexView Milestone 1 Protocol & Compositor Scheduling Spec

This document records the binary TLV wire contracts and post-layout compositor scheduling rules governed by [`core-principles.md`](./rethinking-the-web/core-principles.md).

---

## 0. Standard `https://` Transport & MIME Type Registry

`LexView` runs exclusively over standard **`https://`** (HTTP/3 preferred, HTTP/2 fallback) with **zero custom URI schemes** (`lex://`, `ui://`, `doc://`, `pkg://` are retired). Protocol dispatch uses standard HTTP `Content-Type` and `Accept` negotiation:

| Surface / Payload | HTTP `Content-Type` | Notes |
|---|---|---|
| `LexShell` UI Snapshot | `application/lex-shell` (binary TLV) / `text/lex-shell` (`.lexsh`) | Spatial UI tree |
| `LexShell` Incremental Patch | `application/lex-patch` | Binary `PATCH_TREE` frames |
| `LexDoc` Prose Stream | `text/lex-doc` (`.lexd`) / `application/lex-doc` (binary blocks) | Pure semantic prose |
| Sandboxed `.lexw` Widget | `application/lex-widget` | Paired with `integrity="sha256-..."` (content-addressed cross-origin cache keys off verified SHA-256) |
| Custom Web Font | `font/woff2` | Declared via `<Font role="display\|body\|serif\|mono" src="..." integrity="sha256-..." />`; fetched with zero ambient cookies |
| Media & Bidirectional Tracks | `video/*`, `audio/*`, or `application/moq-track` | Over HTTP/3 Extended `CONNECT` / `WebTransport` on the same `https://` connection |

### Top-Level `Accept` Negotiation & `text/html` Handoff
- Top-level navigations send: `Accept: application/lex-shell, text/lex-doc;q=0.9, */*;q=0.1`.
- If the origin responds with `Content-Type: text/html` (or `application/xhtml+xml`), `LexView` aborts reading the stream body and immediately delegates the `https://` URL to the host OS default browser (or an optional embedded `LexWeb` compatibility tab).
- Same-URL dual-serving: origins may serve `application/lex-shell` / `text/lex-doc` to `LexView` clients and a tiny `text/html` wrapper booting `lexview-shim.wasm` to Chrome, Safari, and Firefox at the exact same `https://` URL.

---

## 1. Binary TLV Opcode Updates (`LexShell`)

Every binary TLV frame maps **1-to-1** to canonical human-readable `.lexsh` text (Principle 7: Lossless Text/Binary Symmetry). No scripting expressions or CSS-style media queries are permitted.

### A. `OP_LEAF_MOUNT (0x23)`
- **Canonical `.lexsh` form:** `<Mount module="..." src="/mail/messages/{thread}" defer="eager|visible|click" expect="doc" />`
- **Wire operands:**
  - `child_slot_id: u32`
  - `surface_type: u8` (`0x00 = LexShell`, `0x01 = LexDoc`, `0x02 = Media`, `0x03 = LexW`)
  - `defer_mode: u8` (`0x00 = Eager`, `0x01 = Visible`, `0x02 = Click`)
  - `expect: u8` (`0x00 = AnyLex`, `0x01 = StrictDoc`, `0x02 = StrictShell`, `0x03 = StrictMedia` — enforces response `Content-Type` regardless of server misconfiguration, e.g. untrusted marketplace seller descriptions requiring `text/lex-doc`)
- **Hot/Cold Arena Invariant:** `UiArena` hot layout arrays (`rule_w`, `rule_h`, `comp_w`, `comp_h`) MUST remain completely untouched by mount lifecycle state. Store `mount_state` (`UNMOUNTED | CONNECTING | ACTIVE | SUSPENDED`), `defer_mode`, and `expect` strictly in cold metadata / slot tables indexed by `child_slot_id`.

### B. `OP_LEAF_IMAGE (0x24)`
- **Canonical `.lexsh` form:** `<Image src="..." aspect="16:9" />`
- **Wire operands:**
  - `aspect_w: u16`
  - `aspect_h: u16`
  - `placeholder_rgba: u32`
  - `uri_len: u16`
  - `uri_bytes: [u8; uri_len]`
- **Zero-CLS Sizing Invariant:** If `ATTR_WIDTH` / `ATTR_HEIGHT` leaves one axis as `MODE_FIT`, Pass 3A derives intrinsic height directly from `comp_w * (aspect_h / aspect_w)` (or width from `comp_h * (aspect_w / aspect_h)`) so un-fetched images cause **zero layout shift**.

### C. `OP_LEAF_FILE_INPUT (0x25)`
- **Canonical `.lexsh` form:**
  ```xml
  <FileInput accept="image/*" max_dim="2048" multiple="true" name="listing_photos" strip_exif="true" />
  ```
- **Wire operands:**
  - `flags: u8` (`Bit 0: multiple`, `Bit 1: strip_exif_gps` [default on for images], `Bit 2: allow_drop`)
  - `field_id: u32` (binds selected file stream handle(s) to enclosing `<Form>` submission)
  - `max_dim_px: u16` (`0` = untouched original bytes; `>0` = optional host GPU/image transcode cap before upload to save mobile bandwidth)
  - `accept_mime_len: u16`
  - `accept_mime_utf8: [u8; accept_mime_len]` (e.g., `image/*`, `application/pdf`)
- **Capability & Cold Storage Invariant:** `.lexw` sandboxes remain zero-filesystem and zero-network by default; they may receive a read-only file buffer handle only when explicitly bound from a user-activated `<FileInput>` via `imports`. Store `<FileInput>` selection lists, upload progress counters, and Origin Session Vault handles in cold slot/session tables—never widen `UiArena` hot Pass 1–3 arrays (`rule_w`, `rule_h`, `comp_w`, `comp_h`).

### D. Site-Defined Brand Themes (`OP_DECL_THEME 0x27`) & Declarative Web Fonts (`OP_DECL_FONT 0x28`)
- **`OP_DECL_THEME (0x27)` — Canonical `.lexsh` form:**
  ```xml
  <Theme name="postmark-paper" scheme="light" bg="#faf7f2" surface="#f2ece2" text="#1f1b16" accent="#b45309" />
  ```
  - Wire operands: `scheme: u8` (`0 = Dark`, `1 = Light`), `name_len: u16`, `name_bytes`, followed by token key-value attributes (`bg`, `surface`, `surface_raised`, `text`, `text_muted`, `accent`, `border_subtle`, `border_strong`, `code_bg`, `badge_bg`, `danger`, `success`) terminated by `OP_END_ATTRS (0x00)`. Unspecified derived tokens (hover/active/soft/muted/border) are synthesized deterministically from the core brand tokens.
  - Sites may lock to a single `<Theme>` or declare a curated light/dark pair; `<Shell theme="auto">` resolves against the host OS `prefers-color-scheme`, while the host toolbar exposes the site's declared palettes (plus an explicit opt-in Reader/High-Contrast accessibility override). Active theme tokens propagate automatically to mounted `.lexw` widgets.
- **`OP_DECL_FONT (0x28)` — Canonical `.lexsh` form:**
  ```xml
  <Font role="display" name="Newsreader" src="/static/fonts/newsreader-700.woff2" weight="700" integrity="sha256-..." />
  ```
  - Wire operands: `role: u8` (`0 = Body`, `1 = Display`, `2 = Serif`, `3 = Mono`), `weight: u16` (e.g. `400`, `600`, `700`), `style: u8` (`0 = Normal`, `1 = Italic`), `name`, `src`, `integrity` strings (length-prefixed `u16`).
  - Only `font/woff2` assets are permitted; hosts fetch with `credentials: "omit"` (zero ambient cookies, zero local-font enumeration) and content-address cache entries by verified `integrity` SHA-256. Upon load, the host invalidates its glyph advance table, text atlas, and `DocLayoutCache` for a single-frame swap.

### E. Navigation Speculation Opt-Out on `ATTR_ACTION (0x39)` & Optimistic Concurrency on `ACTION_TRIGGER (0x20)`
- Reserve **bit 7** of `concurrency: u8` on `ATTR_ACTION (0x39)` as `NO_PREFETCH (0x80)` so dynamic or expensive `GET` endpoints can opt out of automatic hover/touch-down stream speculation.
- `ACTION_TRIGGER (0x20)` includes `base_epoch: u64` (mapped to `If-Match` semantics) so rapid concurrent mutations—such as final-second auction bids or 1-click checkout on changing inventory—are deterministically accepted or rejected with `FORM_STATUS (0x13 -> 409 StaleConflict)` without clobbering dirty user inputs.

### F. Native QUIC Upload Progress & First-Party Origin Session Vault
- **Zero-JS Upload Progress:** When an enclosing `<Form>` submits a `POST` containing `<FileInput>` handles, the compositor opens dedicated unidirectional/bidirectional QUIC data streams per attachment and drives the built-in `pending` byte-progress state directly from QUIC stream ACK offsets.
- **Origin Session Vault:** The compositor stores scoped session capability handles per top-level origin (`https://shop.example`) in a cold session vault and attaches them strictly to top-level QUIC streams initiated by that origin—never implicitly on cross-origin sub-mounts or third-party embeds. Delegated checkout / 3DS challenges mount inside an opaque `<Viewport>` (`src="https://3ds.bank.example/..."`) and emit only a typed `on:verified` signal back to the parent `<Shell>`.

---

## 2. Compositor Frustum Scheduler (Post-Layout, Pre-Fetch)

Immediately after `pass3_heights_and_positions` completes each frame, classify unfetched `KIND_IMAGE` and `UNMOUNTED` `KIND_MOUNT` nodes by their vertical/horizontal distance `d` from the active scroll clip rectangle and map them to RFC 9218 HTTP/3 priorities:

1. **In Viewport (`d == 0`):**
   - **Images:** Request stream at `urgency = 1` with target physical width `req_w = ceil(comp_w * dpi_scale)`.
   - **Mounts (`defer == Eager` or `Visible`):** Transition cold state `UNMOUNTED -> CONNECTING` and open the child stream / `.lexw` sandbox.
2. **Near-Viewport Skirt (`0 < d <= skirt_px`):**
   - Default `skirt_px = 1.5 * viewport_h` (reduced to `0.5 * viewport_h` on metered / low-data links).
   - **Images:** Request stream at `urgency = 5, incremental = true`.
   - **Mounts (`defer == Visible`):** Transition `UNMOUNTED -> CONNECTING`.
3. **Far Off-Screen (`d > skirt_px`):**
   - Do **not** open image streams.
   - Cancel or deprioritize queued image requests that rapid scrolling leaves behind outside `2.0 * viewport_h`.
   - **Mounts (`defer == Click`):** Remain `UNMOUNTED` (rendering lightweight poster/placeholder frame) until hit-test click fires inside `node_rect`.
4. **Navigation Intent Speculation:**
   - When pointer hover dwells `>= 80 ms` (or on pointer/touch-down) over an interactive node with an idempotent `navigate` / `GET` action lacking `NO_PREFETCH (0x80)`, speculatively open the target stream at `urgency = 6` into a short-lived staging slot.

---

## 3. Native SSE-Style Server Push Over Open `https://` `GET` Streams (No WebSockets)

Do **not** introduce WebSockets for `LexShell` or `LexDoc` live updates. Downstream server push uses standard, long-lived HTTP/2 and HTTP/3 `GET` response bodies (the SSE lifecycle model applied directly to binary TLV frames and textual `.lexsh`/`.lexd` streams), while upstream user actions use standard `POST`/`GET` requests multiplexed over the same connection.

### A. Stream Lifecycle on `<Mount>` & Top-Level Loads
- **Finite Snapshot:** Server sends `MOUNT_SNAPSHOT (0x10)` and closes the HTTP response stream (`END_STREAM`). Compositor marks the stream complete and does not reconnect.
- **Live Push Stream (`live`):** Server sends `MOUNT_SNAPSHOT (0x10)` without closing the HTTP response body, flushing subsequent `PATCH_TREE (0x11)`, `TOAST`, or appended `LexDoc` block frames over time (with `Cache-Control: no-cache` and `X-Accel-Buffering: no` for legacy reverse proxies).
- **Wasm Shim Compatibility:** In the browser polyfill, consume live push streams via standard `fetch()` `ReadableStream` (`response.body.getReader()`), avoiding `WebSocket` dependencies completely.

### B. Reconnection, Keep-Alive, & Thundering-Herd Protection
- **Heartbeat Frame (`FrameOp = 0x00 / HEARTBEAT`):** Zero-payload frame (or `#\n` comment line in textual stream mode) ignored by the arena decoder, flushed every ~30–45 s to prevent idle proxy timeouts.
- **Automatic Resume Header (`Lex-Resume-Epoch`):** Equivalent to SSE's `Last-Event-ID`. If an open live `GET` stream drops unexpectedly (without an explicit `STREAM_DONE (0x0F)` frame or `204 No Content`), `LexView` reconnects with **exponential backoff + random jitter**, sending `Lex-Resume-Epoch: <last_applied_epoch>` so the server can either replay missed deltas or send a fresh `MOUNT_SNAPSHOT`.
- **Clean Termination:** A `STREAM_DONE (0x0F)` frame (or HTTP `204 No Content` on reconnect) signals that a live event (e.g., a finished auction or completed AI generation) has concluded permanently and suppresses further reconnects.

---

## 4. Multiplayer Canvas Sync via Parent-Bound HTTP/3 `WebTransport` Capabilities

Keep `.lexw` widgets strictly zero-ambient-network (no arbitrary `fetch` or raw socket syscalls inside `.lexw`) and do **not** introduce WebSockets. For high-frequency collaborative surfaces (Miro/Figma whiteboards, multiplayer editors, CAD), the parent `LexShell` explicitly binds a scoped HTTP/3 `WebTransport` channel capability (`channel:<name>="https://..."`) onto the `<Widget>` tag.

### A. Two-Tier Collaboration Model
- **Discrete Multi-User UIs (Kanban boards, shared checklists, live polls):** Pure `LexShell` — standard open-`GET` SSE push downstream + standard HTTP/3 `POST` actions upstream.
- **Continuous 30–60 Hz Multiplayer Surfaces (Miro/Figma `.lexw` canvases):** Parent-granted `WebTransport` session over the existing `https://` QUIC connection:
  - **Ephemeral Presence (live cursors, laser pointers, camera boxes):** Unreliable **QUIC / WebTransport Datagrams** (RFC 9297) — zero head-of-line blocking, stale dropped packets skipped automatically.
  - **Durable State Deltas (CRDT ops, batched pen strokes, shape transforms):** Reliable **WebTransport Bidirectional Streams** (typically batched every 30–50 ms while rendering locally at 120 Hz).

### B. `.lexw` Host Sandbox ABI Addition (Integer Handles Only — Never URLs or Raw Sockets)
Exposed to `.lexw` instances **only** when explicitly declared by the parent `<Widget channel:sync="https://...">`:
- `host_chan_send_datagram(chan_handle: u32, ptr: *const u8, len: u32) -> i32` *(non-blocking; drops if congested)*
- `host_chan_write_stream(chan_handle: u32, ptr: *const u8, len: u32) -> i32` *(reliable ordered delta pipe)*
- Host callbacks: `lexw_on_chan_datagram(chan_handle: u32, ptr: *const u8, len: u32)` and `lexw_on_chan_stream(chan_handle: u32, ptr: *const u8, len: u32)`.
- **HTTP/2 Corporate Proxy Fallback:** If UDP/443 is blocked on the client network, the compositor (or Wasm shim) transparently multiplexes `host_chan_*` calls over an HTTP/2 Extended `CONNECT` stream so `.lexw` widget bytecode remains 100% transport-agnostic.

---

## 5. Acceptance Checklist
- [ ] Zero scripting expressions, ambient cross-origin credential rules, or CSS-style media queries / layout-shifting attributes introduced.
- [ ] `OP_LEAF_IMAGE (0x24)`, `OP_LEAF_MOUNT (0x23)`, `OP_LEAF_FILE_INPUT (0x25)`, `OP_DECL_THEME (0x27)`, and `OP_DECL_FONT (0x28)` preserve 1-to-1 `.lexsh` text/binary round-tripping.
- [ ] `.lexw` sandbox ABI remains zero-filesystem and zero-network by default (receiving file buffers only when explicitly bound from a user-activated `<FileInput>` capability).
- [ ] `UiArena` hot layout arrays (`rule_w`, `rule_h`, `comp_w`, `comp_h`) remain untouched by mount lifecycle state, `<FileInput>` selection/upload counters, and Origin Session Vault handles (stored exclusively in cold metadata/slot/session tables).
