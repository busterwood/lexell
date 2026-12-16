# LexUI

**What if a graphical app could talk to its display the way a command-line program talks to a terminal?** LexUI is a UI toolkit and a display protocol. Your program describes the interface and responds to events. A separate host handles the window, layout, input, and drawing. That split makes the same app easier to run locally, test without a window, or display over a network.

## The middle ground between terminal escapes and a browser

A terminal program can write text and a few escape sequences to say “move the cursor” or “use this color.” It doesn't need to know how to open a window or draw a glyph. In that sense, terminal output is a little like simple HTML: the program sends a description, and something else draws it. The difference is what you can describe. Terminal escapes mainly address a grid of cells; HTML can describe a tree of controls and content that lays itself out as the window changes.

For a tool that needs a resizable table, an editable field, and an interactive chart, the grid can be too restrictive. But writing a web frontend or tying the app to a desktop windowing API can be more machinery than the tool needs. LexUI takes the terminal's **program and display host** split and gives it an **HTML-like tree of elements**. It doesn't implement HTML, CSS, or JavaScript. It has its own small set of primitives for layout, text, input, scrolling, and drawing.

## An app is a program that speaks a protocol

Say you're building a log viewer. Your program knows how to read logs, apply a filter, and decide what a selected row means. It describes a search field and a list of rows; the host decides where they fit, handles focus and the caret, and draws them. When the filter changes, the host sends an input event back to your program. Your program updates the result list. The [client SDK](lexui/client/lexui.lxl) compares the new view with the old one and sends changes rather than resending the whole tree.

```mermaid
flowchart LR
    app[App: data and behavior] -->|Elements and updates| host[LexUI host: layout, input, drawing]
    host -->|Input and actions| app
    host --> window[Desktop window]
    host --> test[Headless test surface]
```

The app doesn't need a windowing or graphics API. It can ask which rows are visible and build just those plus a buffer. And the host can move a caret or draw a chart crosshair immediately, without asking the app where to put it. The design rule is to keep application decisions in the app and put display work and latency-sensitive interactions in the host.

![Taskman showing a vector CPU chart, process table, and a row detail drawer](lexell/docs/lexui/taskman-cpu-scrubbed.png)

*[Taskman](TASKMAN.md) shows what the same toolkit can compose: vector charts, a table, and a detail drawer. The app supplies the measurements; the host lays out and draws the view.*

## Test the interface without watching the screen

**The problem:** A UI test that clicks a fixed coordinate, sleeps, and compares a screenshot is hard to interpret and easy to break with a theme or window-size change.

**What the split buys you:** The host retains the element tree, so a test can click a button by label, type into an input, resize the viewport, and inspect the resulting layout. [`lexui-ctl`](lexui/tools/lexui_ctl.lxl) can wait for the host to process the interaction instead of guessing how long to sleep. The same UI code can run against a headless host in CI, without a desktop session. You can still use screenshots to check appearance; you don't need them to check that a control worked.

![Graphical Htop showing CPU meters, a filtered process tree, and keyboard shortcuts](lexell/docs/lexui/htop-filtered-tree.png)

*Graphical Htop is an example: its [headless UI test](lexui/tests/htop_ui_headless.lxl) checks filtering, the process inspector, and responsive layout without reading pixels.*

## Remote apps: do you need a remote desktop?

If you need to run arbitrary existing desktop software remotely, a system like Citrix has a job to do. But if you're writing the app and only need to keep its data and logic on a server, why provision a remote desktop just to show one window?

LexUI can carry the **same UI protocol** over a local Unix socket or over **HTTP/3**. The native host on your machine lays out and draws the remote app's interface. It receives element updates rather than a video of a remote desktop, and sends input and actions back. Moving a caret or a crosshair can stay local; a query against server data still takes a round trip. The app has to speak LexUI, and the endpoint needs a LexUI host. This is an alternative architecture for apps built that way, not a way to publish arbitrary desktop apps or a drop-in Citrix replacement.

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
