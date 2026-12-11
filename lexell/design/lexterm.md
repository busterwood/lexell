# lexterm: a Kitty-protocol terminal for Lexil

Status: v0.2 working terminal. It is a tabbed, GPU-rendered terminal for Linux
(Hyprland/Wayland and X11) that speaks the Kitty graphics, keyboard,
text-sizing, notification and progress protocols. It is a clean-room
implementation from the published protocol specifications, not a port of
Kitty's GPLv3 source.

## Decisions

- **Windowing:** SDL3 for Wayland and X11. Measured working on both (X11 via
  XWayland; bare Xorg needs a console session and cannot be started from this
  Wayland login, so `lexterm_smoke.sh` is the manual bare-Xorg check).
- **Rendering:** OpenGL 3.3 core. Lexil's `float` is C `double`, so OpenGL
  `GLfloat` arguments use `math.bitsOf32` and the `*fv` entry points.
  Interleaved vertex attributes use separate VBOs (no `ptr` arithmetic).
- **Text:** Pure-Lexell `tui_ttf` (`tui_ttf` + `tui_ttf_cff` + `tui_ttf_cbdt`) is the
  only font rasterizer; `libfreetype` is no longer linked or used. `tui_ttf`
  handles TrueType (`.ttf`), OpenType/CFF (`.otf`), `.ttc`/`.otc` collections,
  and `CBDT`/`CBLC` colour emoji PNG strikes with an analytic-coverage vector
  rasteriser, sRGB linear-light blending, quarter-pixel glyph positioning with
  per-offset caches and light geometric hinting at small sizes; it shares
  `raster` and `srgb` with future geometry drawing. `lexterm_font.FontSet` adds
  real bold/italic/bold-italic faces, a configurable fallback chain, colour emoji
  and monochrome symbol/CJK fallback; the renderer keys its atlas by the face
  that supplied each glyph. Combining marks are stored as per-cell rune clusters
  in the VT, and `lexterm_shape` shapes non-ASCII runs with HarfBuzz (Arabic and
  Devanagari are verified; a compact RTL run layout is in `lexterm_bidi`).
  `libharfbuzz` remains a runtime dependency for shaping.
- **Scope:** one OS window, tabs, one terminal per tab. No splits, layouts,
  kittens, remote control or sessions.
- **Config:** YAML (`~/.config/lexterm/config.yaml`), not kitty.conf. The
  loader is in `lexterm_config`; the main program applies font file/family/
  fallback/size/line height, padding, colours/palette, shell, scrollback, tab
  bar and progress. See `tools/lexterm.example.yaml`.
- **TERM:** the child gets `xterm-256color` by default so applications work
  without an install. `lexell/tools/install_lexterm_terminfo.sh` installs an
  `xterm-lexterm` entry; `LEXTERM_TERM=xterm-lexterm` selects it.

## Modules

| File | Purpose |
|---|---|
| `lib/lexterm_pty.lxl` | `posix_openpt` + `posix_spawn` with a controlling tty, non-blocking I/O, winsize |
| `lib/lexterm_vt.lxl` | terminal state: UTF-8, VT parser, screen, scroll region, alt screen, SGR, OSC |
| `lib/lexterm_font.lxl` | Pure-Lexell `tui_ttf` FontSet styles/fallbacks/colour emoji, metrics, cached glyphs |
| `lib/lexterm_config.lxl` | YAML config loader, defaults, warnings and errors |
| `lib/lexterm_shape.lxl` | HarfBuzz shaping of a UTF-8 run to glyph ids, clusters, advances and offsets |
| `lib/lexterm_gfx.lxl` | Kitty graphics image store, transmissions, placements, delete/query |
| `lib/lexterm_notify.lxl` | OSC 99 notification parsing/chunking and delivery |
| `lib/tui_ttf.lxl` | TrueType/CFF/TTC/CBDT parser and hinted analytic rasterizer; public glyph API |
| `lib/tui_ttf_cff.lxl` | OpenType CFF / Type 2 CharString outline reader |
| `lib/tui_ttf_cbdt.lxl` | OpenType CBLC/CBDT colour emoji PNG strike loader |
| `lib/raster.lxl` | general antialiased non-zero-winding path rasteriser (exact area coverage) |
| `lib/srgb.lxl` | sRGB/linear tables and gamma-correct blending |
| `cmd/lexterm.lxl` | SDL3/OpenGL platform, event loop, glyph atlas, renderer, mouse/keys, tabs |
| `tools/lexterm.terminfo` | `xterm-lexterm` source; install with the script beside it |

## Interface: `lexterm_pty`

```text
type Pty = record { pub master: int; pub pid: int; pub status: int; pub exited: bool }

spawn(shell: &str, args: []str, cols: int, rows: int) -> Result[Pty, str]
(p: &Pty) read(buf: mut &[byte]) -> int      // >0 bytes, 0 EOF, -1 EAGAIN
(p: &Pty) write(data: &[byte]) -> int
(p: &Pty) resize(cols: int, rows: int)
(p: &Pty) pollExited() -> bool               // waitpid(WNOHANG), sets status/exited
(p: &Pty) terminate()                        // SIGHUP the child group, close master
(p: &Pty) close()
```

The child is a session leader with the slave as its controlling terminal.
The parent environment is inherited, with `TERM`, `COLORTERM` and `LEXTERM`
overridden.

## Interface: `lexterm_vt`

```text
const DEFAULT_FG = -1
const DEFAULT_BG = -2
const FLAG_BOLD=1, DIM=2, ITALIC=4, UNDERLINE=8, BLINK=16, REVERSE=32, HIDDEN=64, STRIKE=128

type Attr = value record { pub fg: int; pub bg: int; pub ul: int; pub flags: int }
type Cell = value record { pub cp: int; pub attr: Attr; pub width: int; pub cluster: int } // width 0 = continuation; cluster 0 = none

type Term = record {
    pub cols: int
    pub rows: int
    pub cells: []Cell
    pub cursorX: int
    pub cursorY: int
    pub cursorVisible: bool
    pub cursorShape: int
    pub title: str
    pub cwd: str
    pub progressState: int       // OSC 9;4: 0 unset, 1 set, 2 error, 3 indeterminate, 4 paused
    pub progressPct: int
    pub dirty: bool
    // parser state is private
}

newTerm(cols: int, rows: int) -> Term
(t: mut &Term) feed(bytes: &[byte])
(t: mut &Term) resize(cols: int, rows: int)
(t: &Term) cell(x: int, y: int) -> Cell
(t: mut &Term) takeReply() -> str       // DSR/DA/window-size replies queued for the PTY
(t: mut &Term) clearDirty()
```

Parser coverage: UTF-8; C0; ESC 7/8/D/E/M/c; CSI cursor movement, erase,
insert/delete, scroll region, SGR (16/256/truecolor, flags, underline colour),
save/restore, modes (?12, ?25, ?1004, ?1049/47/1047, ?7, ?6, ?1, ?2004, ?2026,
SGR/urxvt/SGR-pixel ?1006/?1015/?1016 mouse modes), DECRPM (`CSI ? Pm $ p` /
`CSI Pm $ p`), DSR/DA/`XTVERSION`/`CSI 14/16/18 t` replies, OSC 0/2 title,
OSC 4/10/11/12/104/110/111/112 dynamic colors, OSC 7 cwd, OSC 8 hyperlinks,
OSC 9;4 progress, OSC 22 pointer shapes, OSC 52 clipboard, OSC 66 sizing,
OSC 99 notifications, OSC 133 prompt marks, APC graphics, and DCS/PM/SOS discard
with a size cap. Wide
characters are stored with a continuation cell. The kitty keyboard protocol's
`CSI > flags u`, `CSI < n u`, `CSI = flags;mode u` and `CSI ? u` are parsed
with independent main/alternate-screen stacks and query replies. Width-0 code points attach to
the preceding base cell as a rune cluster (`cluster` 1-based into a per-Term
pool; `clusterRunes`/`cellText`/`viewCellText` read it). Full ZWJ/regional-
indicator segmentation is implemented for ZWJ/skin-tone/regional pairs.

## Interface: `lexterm_font`

```text
type Face = record {
    pub font: tui_ttf.TtfFont
    pub px: int
    pub ascent: int
    pub descent: int       // negative
    pub lineHeight: int
    pub cellW: int
    // glyph cache private
}

loadMono(px: int) -> Option[Face]        // fc-match monospace, then known paths
(f: mut &Face) glyph(cp: int) -> tui_ttf.BitmapGlyph
(f: &Face) has(cp: int) -> bool
(f: &Face) advance(cp: int) -> int
```

`tui_ttf` gains `BitmapGlyph { w,h,ox,oy,adv,alpha }`, `glyph(cp,px)`,
`glyphAt(cp,px,fx,fy)` (quarter-pixel offsets), `hasGlyph(cp)`,
`advancePx(cp,px)` and `setHinting`. The existing tests must keep passing.

## Status (this worktree)

Working and verified on this machine:

- SDL3 + OpenGL window on Wayland/Hyprland and on the SDL X11 driver (X11 was
  tested through XWayland; a bare session needs a console login).
- A real PTY with a controlling tty, shell, typing, Enter/Backspace/arrows,
  Ctrl-C, `stty size`, and window-close cleanup.
- The VT core suite: including SGR, wide runes, combining-mark clusters,
  scroll regions, alt screen, OSC title/progress, replies, resize, parser
  recovery and a bounded scrollback ring with `viewCell` only, plus
  `<Cell cluster>` / `clusterRunes` / `viewCellText` for combined characters. `htop` and `nvim` render and run; a
  screenshot OCRs the htop/nvim text correctly.
- Tabs: Ctrl+Shift+T, Ctrl+Shift+Q (Ctrl+Shift+W alias), Ctrl+Tab /
  Ctrl+Shift+Tab; titles are ellipsized to the tab width; the tab bar
  shows titles, the active tab and an OSC 9;4 progress bar.
- Scrollback (10 000 lines by default), `viewCell`, selection, select-all,
  copy/paste (Ctrl+Shift+A/C/V, bracketed paste when the app asks), SGR mouse
  reporting and wheel scrolling, Shift+PageUp/PageDown/Home/End.
- `config.yaml` with font file/family/size, line height, padding, colours and
  palette, shell and args, scrollback, tab bar and progress; warnings and a
  broken file fall back safely.
- `tui_ttf`: analytic coverage instead of 4x4 supersampling, gamma-correct
  blending, quarter-pixel glyphs, light stem fitting at <=16px, and a shared
  `raster`/`srgb` foundation. At 28px cold rasterisation is ~47% faster; at
  11-14px it is within 1-13% while quality improves.
- Pure-Lexell FontSet: real bold/italic/bold-italic faces, a fallback chain
  (config `font.fallback`), CFF/OTF/`.ttc` outlines, and `CBDT`/`CBLC` colour
  emoji downscaled to two cells; the renderer has separate mono and
  premultiplied-colour passes over one RGBA atlas. Ctrl+Plus/Minus/0,
  Ctrl+keypad plus/minus and Ctrl+Shift+Backspace change/reset the font size at
  runtime (atlas rebuilt, PTY resized). A CFF/OTF font loads through `font.file`.
- SGR dim, blink, strike and styled underlines (single/double/curly/dotted/
  dashed) render; UTF-8, combining marks and width-2 runes do not crash.
- Non-ASCII runs are shaped with HarfBuzz: Arabic/Devanagari reordering and
  marks are exercised, and the shaped glyphs use the atlas' glyph-id cache.
- Kitty keyboard input: flags 1 (disambiguate), 2 (event types), 4 (alternate
  keys), 8 (all keys as escape codes) and 16 (text) emit `CSI u` with
  modifiers, press/repeat/release, including keypad keys; legacy encoding is
  untouched when no flags are set. Push/pop/set/query work per screen.
- Kitty graphics: direct, file, temporary-file and shared-memory
  transmission, PNG/RGB/RGBA/indexed 8/16-bit,
  zlib, chunked uploads, image/placement ids, source/destination rectangles,
  pixel offsets, z order, cursor movement, relative and virtual-parent
  placements, frame loading/composition/animation control and delete/query;
  `kitten icat`
  displays through it. The renderer draws placements from `lexterm_gfx` in
  two z passes, and
  Unicode placeholders (`U=1`): a virtual placement plus U+10EEEE cells with
  row/column diacritics and the image id in the foreground colour are drawn as
  per-cell slices of the image, so they scroll with the text. Real placements
  store the scroll total when they were created and are drawn offset by it.
- OSC 99 notifications: the VT queues raw commands; `lexterm_notify` parses
  identifiers, chunked title/body/buttons, base64, icon, urgency, timeout and
  the `a`/`c` report flags. A small gdbus backend sends `Notify`, a detached
  `gdbus monitor` receives `ActionInvoked`/`NotificationClosed`, and reports
  (`i=<id>`, `button_number`, `p=close`), liveness and capability queries are
  written back to the originating PTY. `a=focus` raises the window; failed
  D-Bus calls fall back to `notify-send`.
- OSC 66 text sizing: a run is now a real grid object. Its top-left cell
  carries a positive run id, its other cells carry the negation, and the
  renderer draws the text once at the head with an on-demand font size per
  scale. Integer and fractional scales work. Runs scroll with their cells,
  are invalidated by overwriting or erasing any covered cell, and copy as one
  string from the head cell. Head cells outside the visible grid are clipped.
- Reflow: width changes rewrap the live grid and stored scrollback at line
  granularity, preserving wide cells and the cursor's view; height changes
  grow/shrink without truncating cells.
- Rendering performance: redraws are damage-gated (dirty only), bidi row
  scans are skipped until RTL text is seen, OSC 66/placeholder scans are
  skipped when none exist, debug env lookups are no longer per glyph, ASCII
  face selection and atlas hits are fast, and `window.vsync` defaults to
  false so a compositor's FIFO cannot cap a terminal at 20 Hz.
- Packaging: `install_lexterm.sh` installs the binary, desktop entry,
  `xterm-lexterm` terminfo and an example config; `lexterm --version` reports
  the release; `LEXTERM_TERM` selects the optional terminfo entry.
- `LXL_CHECK=1` clean on the terminal and on the four module tests.

Known limits: reflow is line-granular (soft wraps are not remembered, so a
resized soft-wrapped line is treated as a hard line); bidi is a compact
one-line RTL run reversal for Hebrew/Arabic (no numbers, embeddings or
mirroring); ASCII ligatures are shaped when HarfBuzz is present and a
ligature-pair is detected; ZWJ emoji, skin tones and regional-indicator pairs
form single clusters, but other multi-base graphemes and full UBA shaping are
not done; OpenType `font.variation` axes are not yet applied in the pure-Lexell rasterizer; the kitty keyboard's base layout key is approximated;
relative graphics placement chains are limited to 16; OSC 99 uses the `gdbus`
command-line client rather than libdbus, and reports are best-effort if that
tool or the desktop daemon is missing; an OSC 66 run whose head has scrolled
off the visible grid is clipped rather than partially drawn; SVG still uses
its own even-odd filler rather than `raster`.
`TERM=xterm-256color` unless the terminfo entry is installed.

Next, in order: add an even-odd mode to `raster` and move SVG geometry onto
it; validate on a bare Xorg login; then keep reducing full-screen redraw
cost with damage rectangles and a bounded glyph cache.

## Acceptance

- Builds with `lxlc -O`.
- Opens on Hyprland; `SDL_VIDEODRIVER=x11` opens too.
- A shell prompt appears; typing, Enter, Backspace, arrows and Ctrl-C work.
- `ls`, `echo`, `cat` and a full-screen TUI (e.g. `htop`) render and resize.
- Window resize updates the PTY (`stty size` agrees).
- No leaked fds or crashes on close; `LXL_CHECK=1` clean.

## Build and test

```sh
cd /home/chris/Work/lexell-lexterm
./lexell/tools/build_lexterm.sh
./lexell/tools/lexterm_smoke.sh          # both SDL drivers, a tiny shell
./lexell/compiler/out/lxlc lexell/cmd/lexterm.lxl -O -o lexell/cmd/out/lexterm
./lexell/compiler/out/lxlc lexell/lib/tests/run/lexterm_vt.lxl -O -o /tmp/vt && /tmp/vt
./lexell/compiler/out/lxlc lexell/lib/tests/run/lexterm_pty.lxl -O -o /tmp/pty && /tmp/pty
./lexell/compiler/out/lxlc lexell/lib/tests/run/lexterm_font.lxl -O -o /tmp/font && /tmp/font
./lexell/compiler/out/lxlc lexell/lib/tests/run/lexterm_config.lxl -O -o /tmp/cfg && /tmp/cfg
./lexell/compiler/out/lxlc lexell/lib/tests/run/lexterm_font.lxl -O -o /tmp/font && /tmp/font
```
