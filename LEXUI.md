# LexUI

**Send controls, not pixels. Run the app here or on a server.** LexUI is a graphical toolkit built around a two-way protocol: the app sends a tree of controls and updates; the host draws it and sends events back.

- **Build the tool, not the windowing stack.** The host lays out the controls, handles input, and switches themes. The app decides what happens when you click or type.
- **Run the app remotely without streaming a desktop.** The same protocol works over HTTP/3; the UI is laid out and drawn on your machine, where the caret can move without waiting for the server.
- **Test what the UI does, not what the pixels look like.** Click a control by label and inspect the resulting tree in a headless test.

![Taskman showing a vector CPU chart, process table, and a row detail drawer](lexell/docs/lexui/taskman-cpu-scrubbed.png)

*In [Taskman](TASKMAN.md), the app supplies the measurements. The LexUI host lays out and draws the charts, table, and detail drawer.*

[See the messages on the wire](#what-goes-over-the-wire) · [How remote apps work](#remote-apps-do-you-need-a-remote-desktop) · [Try the demo](#try-the-toolkit)

## The middle ground between terminal escapes and a browser

A terminal app can say “move the cursor” or “use this color” without knowing how to draw a glyph. What if it could say “give this table the rest of the window” instead? LexUI keeps the terminal's split between the program and its display, but replaces the cell grid with an HTML-like tree of controls. The host can lay out a resizable table, edit a field, and draw an interactive chart without being a browser or running JavaScript.

X11 already let applications run on one machine and display on another. Its core protocol deals in windows, drawing, and input events; the application's toolkit generally owns widget layout. Display PostScript moved drawing to the display server by sending PostScript programs, but those programs described marks on the screen, not controls. LexUI moves the boundary up a level: the host knows that an element is a text field, not just where to draw its letters. That lets it edit text locally and expose the field to a test.

## An app is a program that speaks a protocol

Say you're building a log viewer. Your program knows how to read logs, apply a filter, and decide what a selected row means. It describes a search field and a list of rows; the host decides where they fit, handles focus and the caret, and draws them. When the filter changes, the host sends an input event back to your program. Your program updates the result list. The [client SDK](lexui/client/lexui.lxl) compares the new view with the old one and sends changes rather than resending the whole tree.

```mermaid
flowchart LR
    app[App: data and behavior] -->|Elements and updates| host[LexUI host: layout, input, drawing]
    host -->|Input and actions| app
    host --> window[Desktop window]
    host --> test[Headless test surface]
```

### The host owns layout, not just drawing

The app says **“fit the label to its text, let the filter field grow, and give the scrolling results the remaining height.”** It doesn't send a rectangle for each control. The host's [Clay-inspired layout engine](lexui/host/layout_clay.lxl) measures how wide things want to be, distributes the available width, wraps text at that width, then resolves heights and positions. Width comes before height because a label that fits on one line in a wide window might need three lines in a narrow one.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexui-layout-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexui-layout-light.svg">
  <img alt="An in-process GUI toolkit measures and places controls inside the app. A LexUI app sends layout rules; the host computes the geometry and can reflow it on resize." src="lexell/docs/charts/lexui-layout-light.svg">
</picture>

When the window changes size, the host can lay out the tree it already has. The app doesn't have to recalculate coordinates or resend the tree. If the resize or scroll changes which rows are visible, the host can ask for that range; the app supplies those rows plus a small buffer. The same division lets the host move a caret or draw a chart crosshair without a round trip.

### The host owns themes, too

Switching from Obsidian to Nordic Paper changes the look of an app without restarting it or changing what it does. The host owns the [shared theme catalog](lexui/host/themes.lxl) and tells the app when the active theme changes. That gives every LexUI app the same way to switch themes instead of requiring each one to invent a light and dark palette. An app that defines its own chart colors or custom styles can update them from the selected palette.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexui-themes-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexui-themes-light.svg">
  <img alt="With app-specific palettes, each app decides how to restyle itself. In LexUI, the host selects from a shared catalog and apps can adapt their custom styles." src="lexell/docs/charts/lexui-themes-light.svg">
</picture>

### What goes over the wire?

The protocol is a vocabulary for **describing and updating a live interface**, not a language for writing the app itself. The [wire codec](lexui/host/protocol_wire.lxl) batches binary operations into frames. Most updates and events refer to a specific element by ID, so changing a label doesn't mean rebuilding the window.

| Direction | Example commands | What they do |
|---|---|---|
| App → host | `Mount`, `Move`, `Unmount` | Add, reorder, or remove elements in the host's tree. A `Mount` carries the element kind, its place in the tree, and sizing rules. |
| App → host | `DefineStyle`, `PatchBox`, `PatchText`, `PatchScroll` | Define a style or change an existing element's layout, text, or scroll settings. |
| App → host | `PatchCanvas`, `PatchImageBlob`, `BindKeys` | Supply a vector draw list or an image, or register shortcuts for the host to handle. |
| App → host | `OpenWindow`, `SetFocus`, `SetTheme` | Ask the host to open a window, focus a control, or switch its active theme. |
| Host → app | `Action`, `InputChanged`, `Shortcut` | Report what the user did, such as clicking a control, editing a field, or invoking a bound shortcut. |
| Host → app | `SurfaceInfo`, `VirtualRange` | Report the surface size, scale, and theme, or ask the app for the rows that fit the viewport plus a buffer. |
| App ↔ host | `TermWriteVt` / `TermEvent` | Write VT bytes into an embedded terminal pane and receive terminal events. That stream belongs to the pane; it doesn't describe the rest of the UI. |
| App ↔ host | `SetRoute` / `Navigate`, `StepUpAuth` / `AuthRefresh` | Exchange navigation and authentication messages for native remote sessions. |
| Controller ↔ host | `InspectReq` / `InspectDump`, `InjectInput`, `SetViewport` | Inspect the retained tree and drive the host through its control socket. Injected input is for automation; ordinary apps receive input events. |

**What's deliberately not in the app protocol:**

- **No app logic or callbacks sent to the host.** The host can edit text and detect a click, but it doesn't know how to filter logs or save an invoice. The app does that when it receives the event.
- **No HTML, CSS, JavaScript, or window screenshots needed to describe a view.** The app sends layout rules, not the final position of every widget. `PatchCanvas` can still carry coordinates *inside a chart*, and images are supported as content. Neither is a substitute for the control tree.
- **No opcode for every widget.** There is no `MountDatePicker` or `MountCombobox`. The [widget library](lexui/client/lexui_widgets.lxl) builds these from boxes, inputs, scrolling regions, and overlays; the app side owns the calendar or selection state. A primitive belongs in the host when it needs fast local interaction, platform integration, or rendering support. See [Spec 07's design rule](lexui/specs/07.md#1-host-primitives-vs-client-compositions).

#### Example: filtering a log viewer

These exchanges use real operation names in readable form, not literal wire syntax. Setup, styles, and fields unrelated to the example are omitted.

```text
App  → Host  Mount(id=10, parent=0,  kind=Box)                  // root column
App  → Host  Mount(id=11, parent=10, kind=Input, width=Grow)
App  → Host  Mount(id=12, parent=10, kind=Text,  width=Fit)
App  → Host  PatchText(id=12, text="128 matches")

             Host lays out and draws the tree.
             User types “error”; host edits the field and moves the caret locally.

Host → App   InputChanged(id=11, committed=false, text="error", editSeq=5)
App  → Host  PatchText(id=12, text="3 matches")
```

The edit event describes the field's value, not just a key press. The app decides what `error` means and updates the count. The host keeps the input and its caret as they are; the unchanged controls don't need to be mounted again.

A large result list adds another kind of exchange. The app describes the list's size, but the host knows how many rows actually fit:

```text
App  → Host  Mount(id=13, parent=10, kind=Scroll, height=Grow)
App  → Host  PatchScroll(id=13, totalItems=1000000, rowHPt=24)
Host → App   VirtualRange(scrollId=13, firstRow=0, visibleCount=20, overscan=20)
App  → Host  Mount(id=100, parent=13, kind=Text, height=Fixed(24))  // row 0
App  → Host  PatchText(id=100, text="09:41 Service started")
             … remaining rows in the requested range …
```

Here the app builds rows 0–39, not a million elements. As the viewport moves, the host reports the new range and the app can keep the overlapping rows and send just the changes.

## Test the interface without watching the screen

**The problem:** A UI test that clicks a fixed coordinate, sleeps, and compares a screenshot is hard to interpret and easy to break with a theme or window-size change.

**What the split buys you:** The host retains the element tree, so a test can click a button by label, type into an input, resize the viewport, and inspect the resulting layout. [`lexui-ctl`](lexui/tools/lexui_ctl.lxl) can wait for the host to process the interaction instead of guessing how long to sleep. The same UI code can run against a headless host in CI, without a desktop session. You can still use screenshots to check appearance; you don't need them to check that a control worked.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexui-testing-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexui-testing-light.svg">
  <img alt="A coordinate-based test clicks a screen position and checks pixels. A LexUI headless test clicks by label, waits for the host, and inspects the resulting element tree." src="lexell/docs/charts/lexui-testing-light.svg">
</picture>

![Graphical Htop showing CPU meters, a filtered process tree, and keyboard shortcuts](lexell/docs/lexui/htop-filtered-tree.png)

*Graphical Htop is an example: its [headless UI test](lexui/tests/htop_ui_headless.lxl) checks filtering, the process inspector, and responsive layout without reading pixels.*

## Remote apps: do you need a remote desktop?

If you need to run arbitrary existing desktop software remotely, a system like Citrix has a job to do. But if you're writing the app and only need to keep its data and logic on a server, why provision a remote desktop just to show one window?

LexUI can carry the **same UI protocol** over a local Unix socket or over **HTTP/3**. The native host on your machine lays out and draws the remote app's interface. It receives element updates rather than a video of a remote desktop, and sends input and actions back. Moving a caret or a crosshair can stay local; a query against server data still takes a round trip. The app has to speak LexUI, and the endpoint needs a LexUI host. This is an alternative architecture for apps built that way, not a way to publish arbitrary desktop apps or a drop-in Citrix replacement.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexui-remote-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexui-remote-light.svg">
  <img alt="A pixel-streamed desktop draws the UI on the server and sends frames. A remote LexUI app sends UI updates; the local host lays out and draws the controls and returns events." src="lexell/docs/charts/lexui-remote-light.svg">
</picture>

The [native remote specification](lexui/specs/06.md) covers transport, session resume, authentication, and clipboard policy. There's also a separate WebGL2 browser mirror for local monitoring. It shows a shared running view rather than providing a native remote session. The current mirror is unauthenticated; keep it on loopback in a trusted environment. See the [browser mirror security notes](TASKMAN.md#security-implications).

## Try the toolkit

From the repository root on Linux:

```sh
./lexui/tools/build.sh
./lexui/tools/run_demo.sh workbench --ctrl
```

Open **Commands → Jump to Row #42000** to see a virtual table jump deep into a million-row demo dataset without creating all those rows. Run the `lexui-ctl … inspect` command printed by the launcher to see the same window as a layout tree.

![LexUI Workbench showing a virtual table, a vector sparkline, and an embedded terminal pane](lexell/docs/lexui/workbench.png)

*Workbench puts three kinds of UI in one host-rendered window: a virtual table, a vector chart, and a terminal pane.*

Start with the [Workbench source](lexui/apps/lexui_workbench.lxl), [client SDK](lexui/client/lexui.lxl), or [composite widgets](lexui/client/lexui_widgets.lxl). See the [developer notes](lexui/README.md) for platform support and tests, or [Spec 07](lexui/specs/07.md) for the design boundary between host primitives and app-built controls.
