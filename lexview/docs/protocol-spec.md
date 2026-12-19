# LexView Milestone 1 Protocol & Compositor Scheduling Spec

This document records the binary TLV wire contracts and post-layout compositor scheduling rules governed by [`core-principles.md`](./rethinking-the-web/core-principles.md).

---

## 1. Binary TLV Opcode Updates (`LexShell`)

Every binary TLV frame maps **1-to-1** to canonical human-readable `.lexsh` text (Principle 7: Lossless Text/Binary Symmetry). No scripting expressions or CSS-style media queries are permitted.

### A. `OP_LEAF_MOUNT (0x23)`
- **Canonical `.lexsh` form:** `<Mount module="..." stream="..." defer="eager|visible|click" />`
- **Wire operands:**
  - `child_slot_id: u32`
  - `surface_type: u8` (`0x00 = LexShell`, `0x01 = LexDoc`, `0x02 = Media`, `0x03 = LexW`)
  - `defer_mode: u8` (`0x00 = Eager`, `0x01 = Visible`, `0x02 = Click`)
- **Hot/Cold Arena Invariant:** `UiArena` hot layout arrays (`rule_w`, `rule_h`, `comp_w`, `comp_h`) MUST remain completely untouched by mount lifecycle state. Store `mount_state` (`UNMOUNTED | CONNECTING | ACTIVE | SUSPENDED`) and `defer_mode` strictly in cold metadata / slot tables indexed by `child_slot_id`.

### B. `OP_LEAF_IMAGE (0x24)`
- **Canonical `.lexsh` form:** `<Image src="..." aspect="16:9" />`
- **Wire operands:**
  - `aspect_w: u16`
  - `aspect_h: u16`
  - `placeholder_rgba: u32`
  - `uri_len: u16`
  - `uri_bytes: [u8; uri_len]`
- **Zero-CLS Sizing Invariant:** If `ATTR_WIDTH` / `ATTR_HEIGHT` leaves one axis as `MODE_FIT`, Pass 3A derives intrinsic height directly from `comp_w * (aspect_h / aspect_w)` (or width from `comp_h * (aspect_w / aspect_h)`) so un-fetched images cause **zero layout shift**.

### C. Navigation Speculation Opt-Out on `ATTR_ACTION (0x39)`
- Reserve **bit 7** of `concurrency: u8` as `NO_PREFETCH (0x80)` so dynamic or expensive `GET` endpoints can opt out of automatic hover/touch-down stream speculation.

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

## 3. Acceptance Checklist
- [ ] Zero scripting expressions or CSS-style media queries introduced.
- [ ] `OP_LEAF_IMAGE (0x24)` and `OP_LEAF_MOUNT (0x23)` preserve 1-to-1 `.lexsh` text/binary round-tripping (`<Mount ... defer="visible" />`, `<Image src="..." aspect="16:9" />`).
- [ ] `UiArena` hot layout arrays (`rule_w`, `rule_h`, `comp_w`, `comp_h`) remain untouched by mount lifecycle state (`mount_state` and `defer_mode` live exclusively in cold metadata/slot tables).
