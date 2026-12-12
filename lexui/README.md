# LexUI desktop apps

Design: [Specification 07: Vector canvas, icons, shortcuts, drag-and-drop and composite widgets](specs/07.md). Section 8 records the encodings that shipped.

Spec 07 surface in this tree:

- **Vector canvas** — `Canvas` (kind 6) plus `PatchCanvas`; retained binary draw
  lists for polylines, rounded rects, segments, polygons, circles and labels are
  rebuilt host-side into the single SDF pass (`host/vk_quads.lxl`,
  `client/lexui.lxl`). Crosshair guides, hover reports and `CF_SCALE_TO_BOX` are
  local; `lexui_workbench` draws a live sparkline.
- **Vector icons** — the curated set in `host/icons.lxl` (U+E000–U+E5FF) and
  app paths from `DefineVectorIcon` (U+F000–U+F7FF) rasterize on demand into the
  shared glyph atlas; `client/lexui_widgets.lxl` exposes `Icon.Search` etc.
- **Shortcuts, InputNav, drag-and-drop** — `BindKeys` tables resolve in the
  host (`host/widgets.lxl`), forwarded navigation reaches the client as
  `InputNav`, and 4 pt drags report `Dropped` with Before/Inside/After.
- **Clipboard, policies, animations** — `SetClipboard` (UTF-8/TSV),
  `POLICY_CLIPBOARD_OUT`/`POLICY_FILE_IMPORT`, and spinner/shimmer style kinds
  paced at 16 ms.
- **Composite widgets** — `client/lexui_widgets.lxl` composes combobox, virtual
  tree, date picker, tabs, accordions, checkbox/radio/switch, splitter and
  toast stacks from Box/Grid/Input/Scroll/Canvas/Overlay only.

`./lexui/out/spec07_features_headless` covers the whole surface end to end.

On Linux, install `lexui-host` alongside the app executables or somewhere on `PATH`. Then run `lexui_htop` or `lexui_lxa` directly. From a source build:

```sh
./lexui/tools/build.sh
./lexui/out/lexui_htop
./lexui/out/lexui_lxa --session 51  # replace 51 with your session ID, or omit the option
```

Each app instance starts its own host process and connects over a private Unix socket. The host exits when the app disconnects. No wrapper or background service is required.

To use an already-running host instead, pass `--socket PATH` or set `LEXUI_SOCKET`. The command-line path takes precedence. The app does not start or stop a host it connects to this way. `lexui/tools/run_demo.sh` is still available for developer launches with a control socket or other host options.
