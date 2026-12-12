# LexUI canvas, icons, local interaction and composite widgets

Status: design record opened 2026-12-12 with the spec-07 slice. The normative
wire and widget contract is [lexui/specs/07.md](../lexui/specs/07.md); this note
records the decisions and module boundaries. Remote mode builds on the same
host state and is described in [lexui-remote.md](lexui-remote.md).

## 0. Decisions

1. **No host widget kinds for composite controls.** Comboboxes, trees, date
   pickers, tabs, accordions, checkboxes/radios/switch, splitters and toasts are
   client compositions of Box/Grid/Input/Scroll/Canvas/Overlay. The host keeps
   owning layout, text editing, drawing and *local* interaction only. This keeps
   the wire honest: a new control is app code, not a protocol version.
2. **Canvas is a retained binary draw list, not a display list replay.** A
   Canvas node owns `canvas_flags`, a logical size and a byte string
   (`PatchCanvas 0x16`). The host parses it every frame into the existing single
   instanced SDF pass. Parsing is bounded (100k commands) and malformed trailing
   bytes stop the list rather than corrupting later quads.
3. **One fragment shader, two new SDF modes.** Strokes are oriented capsule
   quads (`QUAD_FLAG_SDF_SEGMENT`), polygon fills are barycentric-coverage
   triangles (`QUAD_FLAG_SDF_TRIANGLE`). A segment carries A/B in `uv_rect.xy/zw`
   and width in `rad_bw.x`; a triangle carries C in `rad_bw.xy`. Rectangles and
   circles reuse the rounded-box mode (circle = radius half-size; stroked circle
   = border). Text labels go through the primary glyph atlas. No second pipeline
   and no swapchain is introduced.
4. **Polygons are ear-clipped on the host.** The command format takes a point
   list; `emitPolygonFill` triangulates it (ear clipping, winding-tolerant) and
   rejects degenerate rings. Fills are flat, not gradients.
5. **Icons are vector paths rasterised into the glyph atlas on demand.** The
   curated set lives in `host/icons.lxl` at U+E000–U+E5FF. Apps register a path
   with `DefineVectorIcon 0x45` in U+F000–U+F7FF, encoded as a compact command
   stream (`M/L/Q/C/Z`, two/four/six f32 operands, optional `W` width). Both are
   measured and drawn as ordinary glyphs at `size_pt * scale`, tinted by the
   normal foreground path, and cached in the same shelf-packed R8 atlas. No icon
   TTF and no second text pipeline.
6. **Extended node flags are a sidecar, not a bitfield redefinition.** The
   16-bit `LayoutNode.flags` keeps its meaning (including `NF_RESIZABLE_COLS`
   and `NF_MULTILINE` and the column-span bits). Opt-in interaction attributes
   live in a per-node `u32` sidecar set by `PatchExtFlags 0x17`:
   `NF_EXT_FORWARD_NAV_KEYS=1, NF_EXT_DRAGGABLE=2, NF_EXT_DROP_TARGET=4,
   NF_EXT_SELECTABLE=8`. Old nodes keep their exact meaning.
7. **Interaction is host-local and report-only.** The host resolves shortcuts,
   forwards InputNav, runs the drag state machine, selects text and copies it.
   It sends no pointer-motion packets and the client is not in the interaction
   loop. `Shortcut`, `InputNav`, `Dropped`, `CanvasHover` are the only reports.
8. **Animations are style bits, not a new wire field.** `StyleDef.fontFlags`
   bits 12–13 (unused before) carry `ANIM_SPINNER`/`ANIM_SHIMMER`; `DefineStyle`
   keeps its size, old hosts ignore the bits. The host rebuilds the arc or
   shimmer band from `time.monotonicNs` and lowers its poll deadline to 16 ms
   only while an animated node is mounted. No client ticks exist.
9. **Clipboard is a policy, and policies belong to origins.** `SetClipboard
   0x47` carries UTF-8 or TSV; `POLICY_CLIPBOARD_OUT` gates writing the OS
   clipboard, while spec 06 adds the per-origin ring and clipboard-in bit. Drag
   and drop stays inside one window: a 4 pt threshold, a 75 % ghost badge,
   `STATE_ACTIVE` on the hovered drop target, and Before/Inside/After on release
   (top/bottom quarter).

## 1. Layers

```
lexui/host/arena.lxl        CanvasPayload, VectorIconDef, key tables, ext flags,
                            drag/selection state, animation bits
lexui/host/protocol_wire.lxl opcodes/encoders; upstream reports
lexui/host/protocol_host.lxl decoders, injected shortcuts/nav/drag, clipboard
lexui/host/widgets.lxl      resolveShortcut, inputForwardsNav, drag/drop, selection
lexui/host/icons.lxl        built-in geometry + app path parser + raster cache
lexui/host/vk_quads.lxl     canvas emit, capsule/triangle SDFs, icons, spinner,
                            shimmer, ghost badge
lexui/host/vk_render.lxl    software fallback for capsules/triangles
lexui/client/lexui.lxl      canvas builder, ext flags, icon/key/clipboard queues
lexui/client/lexui_widgets.lxl  portable composite widgets
lexui/apps/lexui_workbench.lxl  sparkline canvas, icon label, Ctrl+K palette
```

## 2. Wire additions

| Op | Dir | Payload |
|---|---|---|
| `PatchCanvas 0x16` | Down | id:u32, flags:u16, logical_w/h:f32, bytes32 |
| `PatchExtFlags 0x17` | Down | id:u32, and_mask:u32, or_mask:u32 |
| `SetPolicy 0x44` | Down | policy:u32, on:u8 (spec 06 adds the bits) |
| `DefineVectorIcon 0x45` | Down | codepoint:u16, view_box:u16, bytes32 |
| `BindKeys 0x46` | Down | win_id:u16, count:u16, 10-byte records |
| `SetClipboard 0x47` | Down | format:u8, bytes32 |
| `FileDropAccept 0x48` | Down | dst_id:u32, accept:u8 |
| `Shortcut 0x8C` | Up | win_id:u16, action_id:u32, focused_id:u32 |
| `InputNav 0x8D` | Up | input_id:u32, nav_key:u8, mods:u16 |
| `Dropped 0x90` | Up | src_id, dst_id, edge:u8 |
| `CanvasHover 0x91` | Up | canvas_id:u32, x/y:f32 |
| `FileDropOffer 0x92` / `FileDropData 0x93` | Up | file import (policy-gated; transport not linked) |

`KeyBinding` is 8 bytes (scope:u32, keycode:u16, mods:u8, flags:u8); the stored
record adds `actionId` (10 bytes). Modifiers are `SHIFT=1, ALT=2, CTRL=4,
SUPER=8`; platform bits are translated locally.

## 3. Canvas command stream

| Op | Payload |
|---|---|
| `STROKE_POLYLINE 0x01` | rgba:u32, width:f32, count:u16, (x,y):f32 pairs |
| `FILL_RECTS 0x02` | count:u16, (x,y,w,h,radius):f32 ×n, rgba:u32 ×n |
| `STROKE_SEGMENTS 0x03` | rgba:u32, width:f32, count:u16, (ax,ay,bx,by):f32 pairs |
| `FILL_POLYGON 0x04` | rgba:u32, count:u16, (x,y):f32 pairs |
| `DRAW_CIRCLES 0x05` | count:u16, (cx,cy,r,stroke_w):f32, fill:u32, stroke:u32 ×n |
| `DRAW_TEXT 0x06` | x,y:f32, align:u8, size_pt:u8, rgba:u32, len:u16, UTF-8 |

`CF_SCALE_TO_BOX` maps logical coordinates to the node box; otherwise logical
units are points scaled by the window scale. `CF_CROSSHAIR_X/Y` draw
one-physical-pixel guides at the last local pointer position; `CF_REPORT_HOVER`
coalesces `CanvasHover` to 33 ms. Nothing about hover is required for the
crosshair.

## 4. Shortcut and navigation order

For a key event the host resolves, in order:

1. Escape / outside-click dismissal of the topmost focus-trapping modal.
2. Forwarded `InputNav` for a focused single-line Input with
   `NF_EXT_FORWARD_NAV_KEYS` (Down/Up/PageDown/PageUp/Tab/Enter); the local
   default for that key is suppressed.
3. The focused widget's ancestor chain of scoped bindings. A bind inside an
   Input needs `KB_ALLOW_IN_INPUT`; `KB_PREVENT_DEFAULT` (or the absence of the
   allow bit) suppresses the local default.
4. Standard Input editing.
5. Window-global bindings (`scope_widget_id == 0`).

`OF_TRAP_FOCUS` suppresses background scopes and globals, so a modal cannot leak
accelerators. `Ctrl+C` on a selectable text node copies the selected range
under `POLICY_CLIPBOARD_OUT`.

## 5. Composite widget toolkit

`client/lexui_widgets.lxl` is pure client code: combobox (240 pt capped popup,
28 pt keyed rows, forwarded nav, Enter/Escape), virtual tree (flattened visible
rows, keyed), date picker (42 cells, 7×32 pt, month clamp), tabs, accordion,
checkbox/radio/switch, splitter drag and toast stack. Every control composes the
existing kinds, so a host from spec 06 runs them unchanged.

## 6. Verification

`lexui/tests/spec07_features_headless.lxl` drives a real headless host through
canvas payloads, app icons, Ctrl+R bindings, Down→InputNav, drag/drop, clipboard
policy, animation detection, the widget helpers and InspectDump. The desktop
workbench draws a live sparkline, an icon label and a Ctrl+K palette; a captured
frame was checked for stroke pixels. All headless suites and `LXL_CHECK=1` pass.

## 7. Deferred

- Host-side skeleton shimmer merged with spec 06's WAN overscan (the style
  animation exists; the remote table placeholder does not).
- Canvas hit regions beyond hover reports (per-shape tooltips/actions).
- Gradient/multi-colour polygon fills, clipping paths and dashed strokes.
- Icons beyond the curated set: no SVG import, no colour layers.
- A host-native context menu for spec 06 entity links and a file-drop transport.
