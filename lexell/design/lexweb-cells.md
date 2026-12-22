# LexWeb on Cells: the browser as one process with isolated Cells

Status: implemented on `feat/lexweb-cells` (2026-12-22). This note records how the
browser moves from a supervisor + worker-process model (`lexweb-shell` forking
`lexweb-net` and one `lexweb-tab` per origin) to a **Cell-based application**:
Cell 0 is the UI shell, one Cell is the embedded display host (`lexui-host`),
one Cell is the network/storage broker, and each origin gets a renderer Cell.
`--socket PATH` still connects to an existing external `lexui-host` (used by
snapshot/replay tooling), and the standalone `lexui-host` binary remains.

## Why Cells

A Cell is an OS thread with its own Lexell heap, scheduler, reactor and timers,
fenced by x86 protection keys (MPK), and isolated from other Cells by the `send`
rules and a 32-slot process-wide limit. That gives the browser what the process
model gave it — private address space per renderer, fault containment, parallel
workers, zero-copy large buffers — without fork/exec, kernel context switches,
or duplicated interpreter/JIT code pages per tab.

| | before | after |
|---|---|---|
| shell | process 0 | Cell 0 |
| display host (`lexui-host`) | external process | display host Cell (default); external process with `--socket` |
| network/cache broker | `lexweb-net` process | broker Cell |
| renderer per origin | `lexweb-tab` process | renderer Cell |
| isolation | process + Landlock/seccomp | MPK-keyed private heap + per-thread Landlock/seccomp |
| transport | Unix `SEQPACKET` + `SCM_RIGHTS` | in-process socketpairs owned/tracked by each Cell |
| fault | child exit, reaped by shell | `CellFault` (`Panicked`/`MemoryViolation`/...); runtime closes tracked fds |
| crash recovery | Reload spawns a process | Reload spawns a fresh Cell in the same slot pool |

## Runtime additions: per-Cell storage (`percell`)

The Cell compiler refuses any mutable module `var`/`once` global reachable from
`cell.spawn` (design/cells.md 10.3), because one copy in key-0 data would race.
LexWeb's engine and its dependencies had ~45 such globals (CSS parse/cascade/
layout caches, arena/paint id counters, static lookup tables, `sqlite`/`tls`
open counters, crypto precomputed tables, LexJS active-VM/JIT stacks, Web API
active environment, UI tag salt, brotli dictionary, host icon registry).

Instead of deleting all caching or changing the language's global semantics,
the native runtime now has **per-Cell local slots**:

- `rt.c`/`rt_cells` (generated `rtx.lxl`, `rtx_cells.lxl`): 128 slots per Cell
  in `rt_cell` (normal build: one process-wide table). Each pointer slot stores
  an owned boxed value and a drop callback; integer slots store counters.
  `lxllib_local_get/set/clear/iget/iset`; normal and win32 builds implement the
  same ABI. `rt_local_drop_all` runs drop callbacks before the leak check at
  process/worker/worker-cell end (never for a faulted Cell, whose heap is
  reclaimed in bulk).
- `lexell/lib/percell.lxl`: `with[T](key, init, f)`, `take[T]`, `put[T]`,
  `clear[T]`, and integer `iGet/iSet/iAdd`. Values live boxed and owned by the
  slot; `with` keeps the pointer in the slot during `f` so reentrant reads see
  the same value.
- `lexell/lib/percell_keys.lxl`: central slot-number registry.

Migrated modules: `sqlite`, `tls`, `postgres`, `sqlserver`, `oracle`,
`crypto_ecc`, `http` default client, `tui_ttf` sans cache, `js_jit` active
VM/JIT/dummy stacks, `js_t2_loop` trace stats, `web_api` active env,
`css_parse`, `cascade`, `layout`, `paint_lexui`, `arena_dom`, `page_session`
cosmetic sheet, `brotli_dict`, `lexui` tag salt, `lexui/host/icons` app icons,
`os.environ` env-change log. The display host stores `HostState` in a per-Cell
slot (`HOST_STATES`) rather than `gHostStates`; `vk_quads`/`lexterm_box` dropped
their float-bit LUT globals (the conversion is computed directly), and
`platform_linux` passes the SDL wake fd through `SDL_AddEventWatch` userdata
instead of a global so the callback is safe from any SDL thread.
`layout.defaultFontMetrics()` and `page_session.cachedCosmeticSheet()` now return
owned clones (a borrow into a percell slot cannot escape).

### Cell compiler check

`cellcheck.lxl` still follows every address-taken callback of an indirect call's
type. One refinement: when the program contains **zero** address-taken
functions of that type (`nfound == 0`), there is no value the call could
dispatch to (a named function, trampoline or closure would have been marked), so
the call is allowed as dead. This lets a Cell use libraries with unused callback
fields (`http.Tracer`, `wasm_vm.HostImportFn`) without relaxing the check for
real callbacks: constructing a callback of the type marks it and its body is
walked.

## Browser architecture

- **Embedded display host Cell.** `lexui/host/host_core.lxl` contains the host
  implementation (refactored out of `main.lxl`); the standalone `lexui-host`
  binary is a small wrapper that installs a `HostWebBridge` for `--listen`, while
  `lexui/host/cell_entry.lxl` (`runHostCell`) runs the same host core inside a
  Cell of `lexweb-shell`. The shell creates a private runtime dir/socket path
  (`launch_linux.createSocketDir`), spawns the host Cell with a
  `HostCellConfig` channel, and connects with the ordinary `lexui.connect`
  framed protocol over the Unix socket (socket path removed after connect, while
  the bound connection stays live). The display host therefore remains
  protocol-identical: only its endpoint is now a Cell. On normal shutdown
  `closeHostUi` closes the app socket; `--exit-on-app-disconnect` ends the host
  loop and the shell joins the host Cell handle. `--socket PATH` keeps the old
  external host process path for snapshot/replay and debugging. The host Cell
  program does not include the HTTP web UI server: `host_core` calls an optional
  `HostWebBridge` record of named function values; only the standalone
  `lexui-host` binary installs the bridge, so the browser Cell program never
  pulls in `httpserver` (and its signal/global dependencies).
- `lexweb/ipc/cellmgr.lxl` replaces the process supervisor. `CellMgr` owns the
  socketpairs, portal paths and `cell.Handle[int]`s. `start` creates the broker
  Cell with `lexweb/net/net_daemon.runCellWorker` fed by a
  one-shot `cell.channel[NetCellConfig]`; `ensureTabForOrigin` spawns a renderer
  Cell with `lexweb/tab/lexweb_tab.runCellWorker` fed by a
  `TabCellConfig` channel. The worker functions build the existing broker/tab
  cores inside the Cell and use the proven framed protocol over socketpairs.
- **Descriptor ownership in a shared fd table.** Cells share the process fd
  table, so a socketpair end cannot be "closed in the parent" the way fork did.
  The shell creates pairs; the worker receives the numeric fd in its config,
  adopts it with `shm.trackFd` (`lxllib_fd_track` -> `rt_cell_fd_mark`), and
  the Cell runtime closes tracked fds on normal end or fault. `shm.recvFd`
  tracks fds received via `SCM_RIGHTS`; RoBuf memfds are tracked too. A faulted
  renderer closes its `ctrl`/`net`/portal descriptors, so the shell sees EOF on
  its end and joins the Cell handle for `CellFault` detail.
- **Same-origin sharing, sleeping tabs, DevTools** are unchanged at the shell
  level: one renderer Cell multiplexes same-origin `TabSlot`s; eviction stops
  the Cell (reclaiming its heap) and wake spawns a fresh one. A renderer
  fault (tested with the `TCMD_CRASH` hook) is contained per Cell; Reload
  recovers in a fresh Cell.
- **Sandbox:** `enterTabSandbox` still runs inside each renderer Cell (Landlock
  and seccomp are per-thread). Two syscalls were added to the renderer
  allowlist for the Cell runtime: `membarrier` (324) and `pkey_mprotect` (329).
  `shm.ignoreSigpipe` runs once in Cell 0 (signals belong to Cell 0);
  `PR_SET_THP_DISABLE` is done in Cell 0.
- **Memory accounting:** `rt_cell` tracks its keyed regions; `lxllib_self_mem_kib`
  reports their mapped KiB (`shm.cellMemKiB`). Tab state messages use it in a
  Cell build (non-cell builds keep `/proc/self/statm`). `browserMemStats`
  partitions process RSS into tabs (sum of renderer Cell mapped KiB), net
  (broker Cell reported over `NRPC_STATS`), shell (remainder) and the external
  `lexui-host`; with the embedded display host its memory is part of the same
  process RSS and the shell remainder, `hostEmbedded` flags the extra logical
  component in `procCount`, and `hostPid` stays 0.

## Validation

- `./lexweb/out/lexweb-shell --headless --offline --warc lexweb/corpus/warc/wikipedia.warc`
  with `LXL_CHECK=1`: title `Wikipedia — LexWeb Top-50 Corpus (Tier 1)`, 195 DOM
  nodes, 34 styles, 99 boxes, 3 blocked trackers, 10.9 MiB RSS; mode `cells`.
- `lexweb/tests/test_cell_browser.lxl` (renamed from `test_multiproc_portal.lxl`,
  adapted to Cell liveness and `TCMD_CRASH`): **164 checks passed, 0 failures**
  under `LXL_CHECK=1` — distinct origins, cross-origin swap + old Cell reclaim,
  renderer fault containment + Reload recovery, DevTools snapshot/REPL,
  background trim/focus, same-origin sharing, sleeping/eviction/wake,
  cross-portal font/image/link namespacing, deferred background tabs, portal
  disconnect survival and reconnection image restore, clean shutdown.
- All other Lexweb unit/integration binaries compile and pass under
  `LXL_CHECK=1` (CSS/DOM/layout/paint/SVG, LexJS v3 suites, Web API, WASM,
  shell headless, devtools headless, standalone daemon test, tab self-test).
- Library suite: 519 passed, 0 failed, 2 skipped, 37 live not run; JS cell
  smoke tests pass. `percell` probe tests pass in normal and `--cells` builds.

## Fixes found in live cell use

- **Background trim never resumed JS.** `WebRuntime.trimForBackground()` sets
  `backgroundFrozen` (pausing timers/rAF); the restore path
  (`PageSession.restoreFromBackground` -> `recomputeStylesAndLayout`) recomputed
  styles/layout but never cleared the flag, so a tab clicked back after the 30 s
  `[Z]` trim stayed frozen. `WebRuntime.resumeFromBackground()` now clears the
  flag (and marks style/layout dirty); `recomputeStylesAndLayout` calls it when
  `wasTrimmedForBg` was set, covering both cell and in-process paths.
- **Blank canvas after wake/restore with a saved scroll offset.** A reloaded
  page can be shorter than the offset saved before sleeping; `paintViewport`
  painted at that offset, culled every box and emitted an empty page canvas.
  `paintViewport` now clamps the live scroll offset and scroll row to
  `max(0, contentHeight - viewportH)` for culling and painting, so a wake never
  paints an empty viewport (host/worker scroll sync then settles on the clamped
  row).

## Limits and next steps

- **32 Cell slots** total (Cell 0 + embedded display host + broker + at most 29
  origin renderer Cells). Distinct-origin tabs beyond that fail to spawn and
  are reported as crashed tabs; same-origin tabs share. A future LRU origin
  eviction could lift this.
- **Standalone daemons and `--socket`**: the default GUI browser now embeds the
  display host, broker and renderers as Cells, but `--socket PATH` still uses an
  external `lexui-host` process and the `lexweb-net`/`lexweb-tab` binaries
  remain for corpus replay/daemon tests; `lexweb/corpus/replay_headless.lxl`
  still forks them.
- **IPC transport**: the first migration keeps the existing framed protocol
  over in-process socketpairs (descriptor ownership + `SCM_RIGHTS` RoBufs).
  A later step can move shell<->broker<->renderer traffic to typed
  `cell.channel` rings/Exchange-Arena handles, eliminating the socket hops.
- **Per-Cell memory** is mapped-region memory, not kernel RSS per Cell; the
  process total is still `/proc/self/statm`.
- **Windows**: `rt_win.c` implements percell slots as a process-wide table (no
  Cells on Win64); `lexweb-shell`'s Cell backend is native Linux x86-64 only.
