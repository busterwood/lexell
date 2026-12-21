# LexUI desktop apps

## LexDesk on LexellKernel

`lexui-host --desk` runs natively on LexellKernel using
`host/plat_lexkernel/` (`platform.lxl`, `vk_backend.lxl`, `font_shaper.lxl`,
`ipc_client.lxl`, `web.lxl`) and the pure-Lexell dirty-tile SDF rasterizer
`host/fb_raster.lxl`. It reads PS/2 keyboard/mouse events from `/dev/input0`,
renders the 28 px LexBar (workspace pills 1–9, focused title, SLA badge, clock,
launcher) in `host/desk.lxl`, and writes dirty tiles through a write-combining
`/dev/fb0` mapping. No SDL, Vulkan, X11 or Wayland is required.

Key bindings: `Super+Enter` splits the active terminal, `Super+Space` opens the
launcher, `Super+T` launches Taskman over `/run/lexui.sock`, `Super+W` quits
the active full-screen app (or closes the focused tile), `Super+Q` closes the
focused tile, `Super+H/J/K/L` changes focus, and `Super+1..9` switches
workspaces. `Alt+Shift` acts as the Super modifier. LexUI app clients currently
open as full-screen workspaces over the LexBar.

For screenshots, keybindings and build/boot instructions, see the top-level
**[LexDesk](../LEXDESK.md)** document. For the bootable LexOS image build
(`lexell/kernel-poc/scripts/build_lexos_image.sh`), `/etc/lexos.yaml`
modes/`lexinit`, `lexpkg`/LexCAS, `/dev/input0` and `/dev/fb0` APIs,
verification gates, and security/limitations, see the
**[LexOS & LexDesk technical reference](../lexell/kernel-poc/docs/LEXDESK.md)**.

---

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

Spec 06 adds the remote/enterprise surface:

- **`lexui://` deep links and routing** — `host/uri.lxl` parses remote, local
  (`lexui:///path.sock/route`), `https://` and `entity:` URIs; `SetRoute` /
  `Navigate`, route history, Ctrl+L link copy, and an `OpenUri` control op.
  `lexui-host --register-scheme` installs the Linux `x-scheme-handler/lexui`
  handler; `--open-uri URI` forwards to the single-instance control socket.
- **Origin isolation and DLP** — policies, credentials and clipboard rings are
  keyed by origin (`host:port` or `unix:path`). Clipboard-out can be blocked
  without breaking same-origin paste; clipboard-in gates endpoint paste;
  Win64 adds capture protection.
- **In-band auth** — `host/auth.lxl` builds OIDC PKCE requests and validates the
  loopback callback; `Up.AuthRefresh` and `Down.StepUpAuth` complete in-band.
- **WAN behaviour** — QOI/PNG image blobs, `edit_seq`/`ack_edit_seq` cursor
  guard, RTT-adaptive virtual-range overscan (`host/remote.lxl`), and
  `server/session.lxl` capability-by-render validation with 15-minute resume.
- **Federation & HTTP/3 transport** — `DefineLink` span ids, entity URNs with
  default handlers, `MountPortal` sandboxing with a native failure card, and
  real HTTP/3 Extended CONNECT (`:protocol = lexui/v1`) + unidirectional bulk
  asset streams (`host/h3_transport.lxl`, `server/h3_server.lxl`) over the
  stdlib QUIC/HTTP/3 client.

`./lexui/out/spec06_features_headless` and `./lexui/out/spec06_h3_e2e_headless`
cover the primitives and live HTTP/3 protocol end to end.

The browser-facing companion to the native remote protocol is built into
`lexui-host`: `--listen HOST:PORT` serves an embedded HTML/WebGL2 client over
HTTP/3 (with HTTP/2 and HTTP/1.1 fallback), streaming the host's exact SDF quad
list and glyph atlas (`host/web_proto.lxl`, `web_frame.lxl`, `web_hub.lxl`,
`web_server.lxl`, assets in `web/`). The browser sends its viewport size and
device pixel ratio so the host reflows and redraws at the current window size
rather than scaling a fixed frame. Taskman exposes it as a read-only headless
mode:

```sh
./lexui/out/taskman --listen 127.0.0.1:8443   # open https://127.0.0.1:8443/
```

`lexui/out/web_frame_headless` checks the LXWF codec, hub keyframes, input queue
and Taskman read-only wrapper; `python3 lexui/tests/test_web_http3.py` exercises
HTTP/3 + HTTP/2 fallback against a live headless host.

**Security:** the web listener is an unauthenticated local monitoring surface
for trusted use (bind to loopback, e.g. `127.0.0.1`). Anyone who can reach the
port can fetch the live UI frames and post `/api/input` events; there is no
authentication, per-client session isolation, CSRF/Origin protection or
trusted TLS identity by default, and read-only mode does not hide process
details or logs. See [TASKMAN.md](../TASKMAN.md#security-implications)
for the full usage and security model before exposing it beyond localhost.

On Linux, install `lexui-host` alongside the app executables or somewhere on `PATH`. Then run `lexui_htop` or `lexui_lxa` directly. From a source build:

```sh
./lexui/tools/build.sh
./lexui/out/lexui_htop
./lexui/out/lexui_lxa --session 51  # replace 51 with your session ID, or omit the option
```

`lexui_htop --help` lists the console-compatible options, including `-p PID[,PID...]`, `-u USER`, `-s COLUMN`, `-t`, `-d TENTHS`, `-C` and `--once`. The last prints a snapshot without starting a window.

In the process list, use arrows, Page Up/Down, Home and End to select, Enter to inspect, Space to tag and advance, and U to clear tags. F1 opens the full reference; F2 chooses a theme. F3 searches without filtering, F4 filters, F5 toggles the tree and F6 picks a sort column. F7/F8 adjust nice, F9 opens the signal picker, and F10 or q/Q quits. In a picker use arrows and Enter, or Esc to cancel. While typing, letters remain text. Search and filter support `|` alternatives; F3/Shift+F3 step through matches. Enter keeps the query and returns to the list.

Each app instance starts its own host process and connects over a private Unix socket. The host exits when the app disconnects. No wrapper or background service is required.

To use an already-running host instead, pass `--socket PATH` or set `LEXUI_SOCKET`. The command-line path takes precedence. The app does not start or stop a host it connects to this way. `lexui/tools/run_demo.sh` is still available for developer launches with a control socket or other host options.
