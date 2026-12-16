# LexUI

**A retained-mode, GPU-rendered UI toolkit, binary display protocol, and multi-platform host written in [Lexell](README.md) — driving local desktop apps, bare-metal framebuffers, HTTP/3 remote sessions, and WebGL2 mirrors from the same application code.**

LexUI splits user interfaces cleanly between a **client SDK** (`lexui/client/lexui.lxl`) and a **display host** (`lexui-host`). Applications write immediate-mode style `view()` functions in pure Lexell with zero OS or GPU dependencies; the SDK hashes widgets into stable FNV-1a IDs, diffs double-buffered node trees, and streams compact `0x4C58` binary patches over `AF_UNIX` (with `BindShm` locally) or HTTP/3 Extended CONNECT remotely. The host runs a 4-pass Clay layout engine over 64-byte `LayoutNode` records and renders boxes, borders, shadows, text, vector icons, vector canvases, and embedded terminal panes in a single instanced SDF pass.

```mermaid
flowchart LR
    apps["LexUI Apps<br/>Taskman · lexui_lxa · lexui_htop · Workbench"] -->|"0x4C58 binary frames<br/>AF_UNIX + BindShm / HTTP/3"| host["lexui-host<br/>64B LayoutNode arena + 4-pass Clay + VkFrameBuilder"]
    host --> linux["plat_linux<br/>SDL3 + SDL_GPU Vulkan SPIR-V<br/>(SDL_Renderer / software fallback)"]
    host --> win["plat_win64<br/>Win32 + direct vulkan-1.dll WSI<br/>+ ConPTY"]
    host --> kernel["plat_lexkernel<br/>32×32 dirty-tile SDF rasterizer<br/>/dev/fb0..3 + /dev/input0 (LexDesk)"]
    host --> web["WebGL2 companion (--listen)<br/>LXWF over HTTP/3 + HTTP/2/1.1<br/>(read-only monitoring mirror)"]
```

## What it does

- **Immediate-mode API, retained host arena.** Client apps describe UI trees declaratively each frame (`beginRow`, `beginCol`, `text`, `input`, `button`, `beginScroll`, `canvas`, `beginOverlay`, `beginModal`). The SDK diffs against the previous frame's linear node array and emits only changed `Mount`, `Unmount`, `Move`, and `Patch*` opcodes into a `FrameHeader` (`0x4C58`, 8 bytes) batch. A companion Elm-architecture runtime ([`lexui/client/lexui_tea.lxl`](lexui/client/lexui_tea.lxl)) adds `Program[M]`, `Cmd[M]` async tasks/streams, and a `ModalStack`.
- **64-byte `LayoutNode` arena & 4-pass Clay layout.** [`lexui/host/arena.lxl`](lexui/host/arena.lxl) stores every widget in a 64-byte `LayoutNode` (open-addressed `WidgetId` table with free-list recycling and `O(1)` `NF_LAYOUT_BOUNDARY` dirty-root invalidation). [`lexui/host/layout_clay.lxl`](lexui/host/layout_clay.lxl) resolves `Fit`, `Grow`, `Fixed`, and `Percent` axes, multi-line wrapping, and 32-column grids (`NF_LAYOUT_GRID`, `NF_RESIZABLE_COLS`) in four passes.
- **Single-pass SDF GPU renderer.** [`lexui/host/vk_quads.lxl`](lexui/host/vk_quads.lxl) emits 64-byte `GpuQuadInstance` records, a `ClipRect` SSBO, and uploads into a shared 2048×2048 `R8_UNORM` glyph/icon atlas. Rounded rectangles, borders, gradients, top rims, shadows, drop-shadowed overlays, SDF capsules, triangles, and text glyphs draw in one instanced pipeline ([`lexui/host/vk_shaders.lxl`](lexui/host/vk_shaders.lxl)), powered by Lexell's pure-Lexell `tui_ttf` font engine, HarfBuzz shaping, and bidi support.
- **Retained vector `Canvas` & vector icons (Spec 07).** `Canvas` (`kind 6`) and `PatchCanvas` store binary draw lists (`StrokePolyline`, `FillRects`, `StrokeSegments`, `FillPolygon`, `DrawCircles`, `DrawText`) rebuilt host-side into the same SDF pass — including 120 Hz host-local pointer crosshairs (`CF_CROSSHAIR_X/Y`) and `CF_SCALE_TO_BOX` without round trips. Built-in icons (`U+E000–U+E5FF`, [`lexui/host/icons.lxl`](lexui/host/icons.lxl)) and app-defined SVG paths (`DefineVectorIcon`, `U+F000–U+F7FF`) rasterize on demand into the glyph atlas.
- **1M-row virtual scrolling & echo-free inputs.** `Scroll` (`kind 3`) reports `VirtualRange(firstRow, visibleCount, overscan)` so clients mount only visible rows plus overscan (local 20 rows, or RTT-adaptive `clamp(srtt_ms * 1.2, 40, 250)` on WAN). `Input` (`kind 2`) handles local cursor/selection/IME editing and prevents remote flicker via monotonic `edit_seq` / `ack_edit_seq` tracking.
- **Portable composite widgets.** [`lexui/client/lexui_widgets.lxl`](lexui/client/lexui_widgets.lxl) composes comboboxes, virtual trees, date pickers, tabs, accordions, checkboxes, radio buttons, switches, splitters, and toast stacks strictly out of `Box`, `Grid`, `Input`, `Scroll`, `Canvas`, and `Overlay` primitives.
- **Host-local shortcuts, drag-and-drop & animations.** `BindKeys` resolves focus-trapped modal, widget-scoped, and window-global bindings locally in the host; `NF_EXT_FORWARD_NAV_KEYS` forwards `Up`/`Down`/`PageUp`/`PageDown`/`Tab`/`Enter` as `InputNav` while keeping text editing local; `NF_EXT_DRAGGABLE` / `NF_EXT_DROP_TARGET` draw a local 75%-opaque drag ghost after 4 pt and emit `Dropped` (`Before`/`Inside`/`After`); `ANIM_SPINNER` and `ANIM_SHIMMER` pace at 16 ms only while mounted and block idle (`-1`) otherwise.
- **Embedded Kitty/VT terminal panes.** `TermGrid` (`kind 4`, [`lexui/host/grid_vt.lxl`](lexui/host/grid_vt.lxl)) and [`lexui/host/mux.lxl`](lexui/host/mux.lxl) embed full PTY-backed VT/Kitty terminal grids with horizontal/vertical split dividers and tab bars inside the same SDF scene.
- **14 curated themes.** [`lexui/host/themes.lxl`](lexui/host/themes.lxl) ships `obsidian` (dark), `nordic-paper` (light), `cupertino`, `cupertino-light`, `weissach`, `gaydon`, `ingolstadt`, `suzuka`, `atelier`, `wetzlar`, `yamato`, `field`, `oak`, and `reference`, with paired light/dark counterparts and live `SetTheme` switching.
- **Remote HTTP/3, deep links, auth & DLP (Spec 06).** Over WAN, the exact same `0x4C58` frame protocol runs over HTTP/3 Extended CONNECT (`:protocol = lexui/v1`) with unidirectional bulk asset streams (`PatchImageBlob` in QOI/PNG/LZ4), `lexui://` / `lexui+unix://` / `entity:` deep linking (`--register-scheme`, `--open-uri`), OIDC/PKCE + in-band `AuthRefresh`/`StepUpAuth`, origin-keyed DLP flags (`POLICY_CLIPBOARD_OUT`, `POLICY_CLIPBOARD_IN`, `POLICY_SCREEN_CAPTURE_PROTECT`, `POLICY_FILE_IMPORT`), `MountPortal` sandboxing, and 15-minute `SessionToken` rehydration.
- **Deterministic inspection & control (`lexui-ctl`).** [`lexui/tools/lexui_ctl.lxl`](lexui/tools/lexui_ctl.lxl) connects to `--control-socket`, uses `SyncSeq` quiescence barriers (no `sleep()`), dumps the live `S`-line layout tree (`inspect`), and injects clicks, text input, keys, scrolls, pointer events, viewport changes, and theme switches for scripted testing.

## Platform backends

Platform behavior is swapped at compile time via `-L lexui/host/plat_*` with zero conditional OS clutter in the core layout or rendering engine:

| Backend | Target | Windowing & Graphics | IPC & PTY |
|---|---|---|---|
| `plat_linux` | Linux x86-64 | SDL3 + `SDL_GPU` Vulkan SPIR-V (automatic `SDL_Renderer`/software fallback) | `epoll` + `eventfd`, `AF_UNIX`, `shm_open`/`mmap`, POSIX PTYs |
| `plat_win64` | Windows x64 (`--target win64`) | Win32 + direct `vulkan-1.dll` WSI (`VK_KHR_win32_surface`) | Named Pipes, Win32 file mapping, ConPTY (`CreatePseudoConsole`) |
| `plat_lexkernel` | [LexKernel](LEXKERNEL.md) / [LexDesk](LEXDESK.md) | Pure-Lexell 32×32 dirty-tile SDF software rasterizer (`fb_raster.lxl`) directly to `/dev/fb0..3` | `epoll`, `AF_UNIX`, `/dev/input0`, `/dev/lexlink0` (no SDL, Vulkan, X11, or Wayland) |
| `plat_headless` | Offscreen CI / tests | Deterministic headless surface & metrics (`8×16` cell metrics) | In-memory / Unix socket test harness |

## Applications built on LexUI

| Application | Description | Entrypoint / Docs |
|---|---|---|
| **Taskman** | Linux Task Manager with 30s rolling process rings, 60s/30s vector graphs, time-travel scrubbing, unprivileged `NETLINK_SOCK_DIAG` network attribution, systemd cgroup v2 monitoring, and `--listen` HTTP/3 WebGL2 mode | [`lexui/apps/lexui_taskman.lxl`](lexui/apps/lexui_taskman.lxl) · [TASKMAN.md](TASKMAN.md) |
| **LXA GUI (`lexui_lxa`)** | Native graphical client for the `lxa` coding agent built on `lexui_tea`, displaying sessions, subagents, diffs, and tool timelines | [`lexui/apps/lexui_lxa.lxl`](lexui/apps/lexui_lxa.lxl) · [LXA.md](LXA.md) |
| **Htop GUI (`lexui_htop`)** | Native graphical Linux process & CPU/memory viewer sharing collectors with Lexell's `htop` | [`lexui/apps/lexui_htop.lxl`](lexui/apps/lexui_htop.lxl) |
| **LexUI Workbench** | Flagship showcase combining a query `Input`, a 1,000,000-row virtualized `Scroll` table, Command Palette & modal overlays, a live sparkline `Canvas`, an embedded Kitty PTY terminal, and a secondary OS Inspector window | [`lexui/apps/lexui_workbench.lxl`](lexui/apps/lexui_workbench.lxl) |
| **LexDesk** | Experimental native tiling desktop (`lexui-host --desk`) on LexellKernel/LexOS with a 28 px LexBar, workspaces `1–9`, tiled BusyBox `ash` terminals, launcher palette, and multi-head GOP / DP MST hot-attach | [`lexui/host/desk.lxl`](lexui/host/desk.lxl) · [LEXDESK.md](LEXDESK.md) |

## Quick SDK example

Applications describe UI state inside a `render` pass using stable `lexui.tag(...)` IDs; `ui.virtualRange(...)` handles 1,000,000-row virtual scrolling while overlays and modals layer cleanly on top:

```lexell
import "../host/arena"
import "../client/lexui"

fn render(ui: mut &lexui.Ui, app: mut &LiveApp, w: int, h: int) {
    let _root = ui.beginBox(lexui.tag(&"root"), arena.NF_DIR_COL, STYLE_PANEL,
                            arena.packPad(8, 8, 8, 8), 8,
                            arena.axisFixed(w), arena.axisFixed(h))

    let _tb = ui.beginRow(lexui.tag(&"toolbar"), STYLE_PANEL,
                          arena.packPad(4, 4, 4, 4), 8,
                          arena.axisGrow(1), arena.axisFixed(44))
    app.queryInputId = ui.input(lexui.tag(&"query-input"), &app.queryText, STYLE_INPUT,
                                arena.packPad(8, 8, 6, 6), arena.axisGrow(1), arena.axisFixed(34))
    app.runQueryBtnId = ui.button(lexui.tag(&"run-query"), &"Run Query", STYLE_BTN,
                                  arena.packPad(10, 10, 6, 6), arena.axisFit(), arena.axisFixed(34))
    ui.endBox()

    app.scrollId = ui.beginScroll(lexui.tag(&"table-scroll"), STYLE_PANEL,
                                  u32(0), 0, arena.axisGrow(1), arena.axisGrow(1),
                                  1000000, 24, -1)
    let vr = ui.virtualRange(app.scrollId, 29, 10)
    for rIdx in max(0, vr.firstRow - vr.overscan)..min(1000000, vr.firstRow + vr.visibleCount + vr.overscan) {
        let _rid = ui.beginKeyedRow(rIdx, arena.NF_INTERACTIVE, STYLE_ROW,
                                    arena.packPad(8, 8, 2, 2), 8,
                                    arena.axisGrow(1), arena.axisFixed(24))
        let _rt = ui.text(lexui.tag(&"row-txt"), &("Row #" + rIdx.toStr()), STYLE_ROW,
                          arena.axisFit(), arena.axisFit())
        ui.endKeyedRow()
    }
    ui.endScroll()
    ui.endBox()
}
```

## Build and run

From the repository root:

```sh
./lexui/tools/build.sh
```

This builds `lexui-host` (Linux, headless, LexKernel, and Windows x64), `lexui-ctl`, the desktop apps (`taskman`, `lexui_htop`, `lexui_lxa`, `lexui_workbench`, plus `*-lexkernel` variants), and the full headless and live test suites under `lexui/out/`.

### Launch apps and demos

Linux apps automatically spawn a private `lexui-host` over a temporary `AF_UNIX` socket and exit cleanly when the window closes, or connect to an existing host via `--socket PATH` / `LEXUI_SOCKET`:

```sh
./lexui/out/taskman
./lexui/out/lexui_htop
./lexui/out/lexui_lxa
./lexui/out/lexui_workbench
```

Use [`lexui/tools/run_demo.sh`](lexui/tools/run_demo.sh) to launch any demo with theme flags, X11 fallback, or an attached `lexui-ctl` control socket:

```sh
./lexui/tools/run_demo.sh workbench --theme cupertino --ctrl
./lexui/tools/run_demo.sh htop --light
./lexui/tools/run_demo.sh lxa --x11
```

### Browser mirror over HTTP/3 (`--listen`)

`lexui-host --listen HOST:PORT` embeds an HTTPS/HTTP/3 server ([`lexui/host/web_server.lxl`](lexui/host/web_server.lxl), [`lexui/web/app.js`](lexui/web/app.js)) that streams the host's exact 64-byte `GpuQuadInstance` lists and glyph atlas (`LXWF` framing) to a WebGL2 client over HTTP/3 (with HTTP/2 and HTTP/1.1 fallback):

```sh
./lexui/out/taskman --listen 127.0.0.1:8443   # open https://127.0.0.1:8443/
```

> **Security:** `--listen` is an unauthenticated, shared-state local monitoring surface intended for loopback (`127.0.0.1`) use on a trusted machine. Anyone who can reach the port can read `/stream` and post `/api/input` events; `readOnlyOps` guards mutating actions in Taskman rather than hiding displayed telemetry. See [TASKMAN.md](TASKMAN.md#security-implications) before exposing it beyond localhost.

### Host and `lexui-ctl` options

```text
usage: lexui-host [--headless] [--socket PATH] [--control-socket PATH]
                  [--font-size N] [--shell PATH] [-e CMD [ARGS...]] [--tabs N]
                  [--smoke N] [--dump] [--capture PATH] [--x11]
                  [--no-pty] [--exit-on-app-disconnect] [--desk]
                  [--listen HOST:PORT] [--tls-cert PATH] [--tls-key PATH]
```

```sh
./lexui/out/lexui-ctl --socket /tmp/ctrl.sock inspect
./lexui/out/lexui-ctl --socket /tmp/ctrl.sock click --label "Run Query"
./lexui/out/lexui-ctl --socket /tmp/ctrl.sock theme next
```

## How it is built

| Area | Files | Purpose |
|---|---|---|
| **Arena & layout** | [`lexui/host/arena.lxl`](lexui/host/arena.lxl), [`layout_clay.lxl`](lexui/host/layout_clay.lxl), [`input_geom.lxl`](lexui/host/input_geom.lxl) | 64-byte `LayoutNode` slab, `O(1)` dirty-root invalidation, 4-pass Clay solver, and caret/selection geometry |
| **Wire protocol** | [`lexui/host/protocol_wire.lxl`](lexui/host/protocol_wire.lxl), [`protocol_host.lxl`](lexui/host/protocol_host.lxl) | `0x4C58` `FrameHeader` codec, `BindShm`, `SyncSeq` barriers, and `S`-line `InspectDump` |
| **Rendering** | [`lexui/host/vk_quads.lxl`](lexui/host/vk_quads.lxl), [`vk_render.lxl`](lexui/host/vk_render.lxl), [`vk_vulkan.lxl`](lexui/host/vk_vulkan.lxl), [`vk_shaders.lxl`](lexui/host/vk_shaders.lxl), [`fb_raster.lxl`](lexui/host/fb_raster.lxl), [`icons.lxl`](lexui/host/icons.lxl), [`images.lxl`](lexui/host/images.lxl), [`themes.lxl`](lexui/host/themes.lxl) | 64-byte `GpuQuadInstance` builder, SPIR-V Vulkan + SDL fallback, Win64 WSI, LexKernel 32×32 dirty-tile rasterizer, vector icons, QOI/PNG/LZ4 images, and 14 themes |
| **Host interaction & desk** | [`lexui/host/widgets.lxl`](lexui/host/widgets.lxl), [`grid_vt.lxl`](lexui/host/grid_vt.lxl), [`mux.lxl`](lexui/host/mux.lxl), [`desk.lxl`](lexui/host/desk.lxl), [`main.lxl`](lexui/host/main.lxl) | Local shortcuts, drag-and-drop, Kitty/VT grid panes, split/tab mux, LexDesk shell, and event loop |
| **WAN & WebGL2** | [`lexui/host/uri.lxl`](lexui/host/uri.lxl), [`auth.lxl`](lexui/host/auth.lxl), [`links.lxl`](lexui/host/links.lxl), [`remote.lxl`](lexui/host/remote.lxl), [`h3_transport.lxl`](lexui/host/h3_transport.lxl), [`web_proto.lxl`](lexui/host/web_proto.lxl), [`web_frame.lxl`](lexui/host/web_frame.lxl), [`web_hub.lxl`](lexui/host/web_hub.lxl), [`web_server.lxl`](lexui/host/web_server.lxl), [`lexui/web/app.js`](lexui/web/app.js) | `lexui://` routing, OIDC/PKCE, DLP/portals, HTTP/3 Extended CONNECT client, and LXWF/WebGL2 browser mirror |
| **Platform shims** | `lexui/host/plat_{linux,win64,lexkernel,headless}/` | Compile-time selectors for windowing, GPU/framebuffer backend, font shaper, IPC, and web bridge |
| **Client SDK** | [`lexui/client/lexui.lxl`](lexui/client/lexui.lxl), [`lexui_tea.lxl`](lexui/client/lexui_tea.lxl), [`lexui_widgets.lxl`](lexui/client/lexui_widgets.lxl), [`launch_linux.lxl`](lexui/client/launch_linux.lxl) | Retained immediate-mode SDK, TEA runtime, composite widgets, and private host launcher |
| **Remote server** | [`lexui/server/session.lxl`](lexui/server/session.lxl), [`h3_server.lxl`](lexui/server/h3_server.lxl) | Headless server session management, capability-by-render validation, 15-minute resume, and HTTP/3 server framing |
| **Tools** | [`lexui/tools/build.sh`](lexui/tools/build.sh), [`run_demo.sh`](lexui/tools/run_demo.sh), [`lexui_ctl.lxl`](lexui/tools/lexui_ctl.lxl), [`gen_vk_shaders.py`](lexui/tools/gen_vk_shaders.py), [`gen_web_assets.py`](lexui/tools/gen_web_assets.py) | Build script, demo launcher, CLI inspector/driver, SPIR-V shader generator, and embedded web asset bundler |

## Tests

After running `./lexui/tools/build.sh`, the headless and HTTP/3 suites verify layout, wire framing, apps, Spec 06/07 features, and the WebGL2 server deterministically under `LXL_CHECK=1`:

```sh
LXL_CHECK=1 ./lexui/out/phase1_grid_headless
LXL_CHECK=1 ./lexui/out/phase2_layout_headless
LXL_CHECK=1 ./lexui/out/phase2_mux_headless
LXL_CHECK=1 ./lexui/out/phase4_protocol_headless
LXL_CHECK=1 ./lexui/out/phase5_ui_headless
LXL_CHECK=1 ./lexui/out/phase6_workbench_headless
LXL_CHECK=1 ./lexui/out/spec04_grid_headless
LXL_CHECK=1 ./lexui/out/spec06_features_headless
LXL_CHECK=1 ./lexui/out/spec06_h3_e2e_headless
LXL_CHECK=1 ./lexui/out/spec07_features_headless
LXL_CHECK=1 ./lexui/out/htop_ui_headless
LXL_CHECK=1 ./lexui/out/lxa_ui_headless
LXL_CHECK=1 ./lexui/out/taskman_ui_headless
LXL_CHECK=1 ./lexui/out/web_frame_headless
python3 lexui/tests/test_web_http3.py
```

## More documentation

- [LexUI developer notes](lexui/README.md) — Spec 06/07 surface checklist, `lexui_htop` / `lexui_lxa` CLI usage, and LexDesk host overview.
- [Specification 06](lexui/specs/06.md) — HTTP/3 transport, enterprise auth, `lexui://` deep linking, WAN resilience, DLP policies, and federation.
- [Specification 07](lexui/specs/07.md) — Retained vector canvas, vector icons, shortcuts, drag-and-drop, composite widgets, and reconciled wire opcodes.
- [Taskman](TASKMAN.md) · [LexDesk](LEXDESK.md) · [lxa](LXA.md) · [LexTerm](LEXTERM.md)
