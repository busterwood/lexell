# LexUI

**LexUI is the desktop UI toolkit behind Taskman, graphical Htop, and the LexDesk workspace.** Try it to find what slowed down your machine, browse processes with familiar Htop keys, or build a Lexell app without writing your own windowing, input, or rendering code.

[Try it on Linux](#try-it-on-linux) · [Build a desktop tool](#3-build-a-desktop-tool-without-building-a-windowing-stack)

## 1. Find what slowed down your machine with Taskman

**The problem:** Your fans spin up or a build stalls, but the process that caused it is gone by the time you open a monitor. A live CPU number tells you what's happening now, not what happened a few seconds ago.

**How Taskman helps:** Start on **Overview** to see which resource spiked. Open **CPU**, **Memory**, or another monitor in the sidebar to see a history graph above the processes using that resource. Click the spike to pause and move the graphs and tables back to that moment. Select a process to see its own 30-second history in the bottom drawer. **Resume Live** takes you back to the present.

<picture>
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/taskman/taskman-overview-light.png">
  <img alt="Taskman Overview with resource sparklines, a table ranked by recent usage, and a selected process's history in the bottom drawer" src="lexell/docs/taskman/taskman-overview-dark.png">
</picture>

*Start with Overview to pick a resource, then use its monitor to match a spike to a process.*

![Taskman CPU monitor paused 21 seconds in the past, with a synchronized graph and the What's Using CPU table](lexell/docs/lexui/taskman-cpu-scrubbed.png)

*In this sample, Taskman is paused 21 seconds back. The CPU graph and the process ranking both show that moment, with `burst-worker` at the top. Switch to **Logical Cores** if the whole-machine number looks low but a single-threaded job is still slow.*

→ [More Taskman screenshots, shortcuts, and monitoring details](TASKMAN.md)

## 2. Inspect a process without leaving the keyboard

**The problem:** Sometimes you know what to look for. You want to find a process by name, check what started it, and get back to work without clicking through dashboards.

**How graphical Htop helps:** You get CPU and memory meters next to a live process table, with the familiar Htop keys. Use **F3** to find a match without hiding other rows, **F4** to narrow the list, or **F5** to see parent and child processes. Press **Enter** on a row to inspect it. This is `lexui_htop`, the graphical app, not the console `htop` running in a terminal pane.

![Graphical Htop with per-core CPU meters and a filtered process tree showing an indented child process](lexell/docs/lexui/htop-filtered-tree.png)

*In this sample, **Filter** narrows the list to `svc_1` matches, and **Tree** shows which process is a child.* The same graphical app also [runs in a LexDesk workspace](LEXDESK.md#lexui-htop-app-superspace-then-h).

→ [Htop options and keyboard controls](lexui/README.md) · [LexDesk launcher and workspaces](LEXDESK.md)

## Try it on Linux

From the repository root, build once and launch whichever app you want:

```sh
./lexui/tools/build.sh
./lexui/out/taskman
./lexui/out/lexui_htop
```

Each app starts a private `lexui-host` for its window. You don't need to start a background service. For a terminal snapshot instead, add `--once` to either command. To try a light theme, run `./lexui/out/taskman --theme nordic-paper` or `./lexui/tools/run_demo.sh htop --light`.

### Keep Taskman open in a local browser tab

If you prefer a browser tab to another desktop window, Taskman can mirror the same view. Start it with:

```sh
./lexui/out/taskman --listen 127.0.0.1:8443
```

Open <https://127.0.0.1:8443/> in a WebGL2-capable browser. Expect a certificate warning with the default self-signed certificate. You can switch tabs and scrub graphs, but the browser and native window share the same view state, and Taskman disables process and service actions in both.

**Keep this on loopback and use it only from a trusted machine and browser.** The listener has no authentication: anyone who can reach it can read what Taskman displays, including process details, and send navigation or other input. The mutation guard does not protect the data. See [Taskman's browser setup and security notes](TASKMAN.md#security-implications).

## 3. Build a desktop tool without building a windowing stack

**The problem:** A useful tool may need a large table, charts that respond to the pointer, and a terminal pane. Those are expensive to build from scratch, especially if the app needs to work on more than one display backend.

**How LexUI helps:** Your app describes its view and handles app events. The [client SDK](lexui/client/lexui.lxl) sends changes to `lexui-host`, which owns layout, rendering, and input. Text editing and chart crosshairs can respond in the host without waiting on the app, and long tables need to build only the visible rows plus a small buffer.

Try `./lexui/tools/run_demo.sh workbench` and choose **Commands → Jump to Row #42000**. The table jumps there without building thousands of rows first. **Hide Term** gives the table the whole window; **Show Term** brings the terminal and its chart back.

![LexUI Workbench with its million-row demo table on the left and a sparkline and embedded terminal on the right](lexell/docs/lexui/workbench.png)

*Workbench uses sample data to show how a virtual table, a chart, and a terminal fit into one window.*

For an app with more involved state, see the [graphical lxa client](lexui/apps/lexui_lxa.lxl), which brings coding sessions, diffs, and tool timelines into a desktop window (`./lexui/out/lexui_lxa`).

```mermaid
flowchart LR
    app[Your app: data and view] -->|UI changes| host[lexui-host: layout, rendering, input]
    host -->|App events| app
    host --> desktop[Linux or Windows window]
    host --> desk[LexDesk framebuffer]
    host --> ci[Headless test surface]
```

Linux ships the app examples above. The Windows x64 build includes the host and Workbench; LexKernel builds include Taskman, Htop, and lxa for use on [LexDesk](LEXDESK.md). Headless builds are for tests, not a desktop session.

### Where to go next

- **Build a view:** Start with the [Workbench source](lexui/apps/lexui_workbench.lxl), the [client SDK](lexui/client/lexui.lxl), and [composite widgets](lexui/client/lexui_widgets.lxl). The [TEA runtime](lexui/client/lexui_tea.lxl) adds model/update/view, async commands, and modal state.
- **Debug layout or automate an interaction:** Run `./lexui/tools/run_demo.sh workbench --ctrl`, then use the printed `lexui-ctl … inspect` command to see the live layout tree. [The control tool](lexui/tools/lexui_ctl.lxl) also drives clicks, keys, and scrolling in tests.
- **Read about the protocol and test suites:** See the [LexUI developer notes](lexui/README.md), [Spec 07: canvas and widgets](lexui/specs/07.md), and [Spec 06: native remote sessions](lexui/specs/06.md). Native HTTP/3 remote sessions are a separate path from Taskman's shared browser mirror.
