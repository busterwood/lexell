# lexterm: a Kitty-protocol terminal for Lexil

Status: Phase 0 walking skeleton. The target is a tabbed, GPU-rendered terminal
for Linux (Hyprland/Wayland and X11) that speaks the Kitty graphics, keyboard,
text-sizing, notification and progress protocols. It is a clean-room
implementation from the published protocol specifications, not a port of
Kitty's GPLv3 source.

## Decisions

- **Windowing:** SDL3 for Wayland and X11. Measured working on both (X11 via
  XWayland; a bare Xorg session is still a test item).
- **Rendering:** OpenGL 3.3 core. Lexil's `float` is C `double`, so OpenGL
  `GLfloat` arguments use `math.bitsOf32` and the `*fv` entry points.
  Interleaved vertex attributes use separate VBOs (no `ptr` arithmetic).
- **Text, phase 0:** `tui_ttf` (pure Lexil). It already parses TrueType,
  composites and cmap 4/12, and rasterizes at 4x4 supersampling. It is fast
  enough for an atlas (95 ASCII glyphs cold at 11 px: ~0.6 ms; warm: ~40 us).
- **Text, later:** a `FontEngine` interface with FreeType (and HarfBuzz for
  shaping/fallback/emoji) as the production backend. `tui_ttf` stays as the
  fallback and test oracle. Do not extend `tui_ttf` with hinting/CFF/colour.
- **Scope:** one OS window, tabs, one terminal per tab. No splits, layouts,
  kittens, remote control or sessions in phase 0/1.
- **Config:** YAML (`config.yaml`), not kitty.conf. Phase 1.
- **TERM:** `xterm-lexterm` eventually; phase 0 uses `xterm-256color` so
  existing applications work without a terminfo install.

## Modules

| File | Purpose |
|---|---|
| `lib/lexterm_pty.lxl` | `posix_openpt` + `posix_spawn` with a controlling tty, non-blocking I/O, winsize |
| `lib/lexterm_vt.lxl` | terminal state: UTF-8, VT parser, screen, scroll region, alt screen, SGR, OSC |
| `lib/lexterm_font.lxl` | monospace face loading, metrics, cached glyph bitmaps |
| `lib/tui_ttf.lxl` | existing TrueType parser/rasterizer; add a public glyph API |
| `cmd/lexterm.lxl` | SDL3/OpenGL platform, event loop, glyph atlas, renderer, input, tabs |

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
type Cell = value record { pub cp: int; pub attr: Attr; pub width: int } // width 0 = continuation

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

Phase 0 parser coverage: UTF-8; C0; ESC 7/8/D/E/M/c; CSI cursor movement,
erase, insert/delete, scroll region, SGR (16/256/truecolor, flags, underline
colour), save/restore, modes (?25, ?1049/47/1047, ?7, ?6, ?1, ?2004, mouse
modes accepted and ignored), DSR/DA replies, OSC 0/2 title, OSC 7 cwd,
OSC 9;4 progress, unknown OSC/DCS/APC discarded with a size cap. Wide
characters are stored with a continuation cell; combining marks are a phase 1
item (documented limitation).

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
`hasGlyph(cp)` and `advancePx(cp,px)`. The existing tests must keep passing.

## Phase 0 status (this worktree)

Working and verified on this machine:

- SDL3 + OpenGL window on Wayland/Hyprland and on the SDL X11 driver (X11 was
  tested through XWayland; a bare Xorg session is still to test).
- A real PTY with a controlling tty, shell, typing, Enter/Backspace/arrows,
  Ctrl-C, `stty size`, and window-close cleanup.
- The VT core: 134 checks, including SGR, wide runes, scroll regions, alt
  screen, OSC title/progress, replies, resize and parser recovery. `htop` and
  `nvim` render and run; a screenshot OCRs the htop/nvim text correctly.
- Tabs: Ctrl+Shift+T, Ctrl+Shift+W, Ctrl+Tab / Ctrl+Shift+Tab; the tab bar
  shows titles, the active tab and an OSC 9;4 progress bar.
- `tui_ttf` glyphs at 11, 14 and 28 px; Ctrl+Plus/Minus/0 changes the font
  size at runtime (the atlas is rebuilt and the PTY resized). UTF-8 and
  width-2 runes do not crash.
- `LXL_CHECK=1` clean on the terminal and on all three module tests.

Known phase-0 limits: no scrollback/reflow, no mouse reporting or paste, no
Kitty graphics/keyboard/text-sizing/notification protocols yet, no font
fallback or colour emoji, no combining-mark attachment, `TERM=xterm-256color`
(no `xterm-lexterm` terminfo yet), and erased cells use the default attribute.

Next, in order: scrollback + selection + clipboard + mouse/paste; `config.yaml`
and keybindings; the Kitty keyboard and graphics protocols; text sizing,
notifications and progress in the tab bar; FreeType/HarfBuzz fallback; a
performance pass against Kitty's benchmark and a bare-Xorg test.

## Phase 0 acceptance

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
```
