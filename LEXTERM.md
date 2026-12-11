# LexTerm

**A Kitty-protocol terminal written in Lexell, rendered by the GPU.**

LexTerm is a tabbed terminal for Linux, built on SDL3 and its GPU API (Vulkan
with precompiled SPIR-V shaders, falling back automatically to SDL3's 2D/software
renderer when no Vulkan swapchain is available). It is a clean-room implementation from the
published protocols, not a port of Kitty's GPLv3 source. It runs on
Hyprland/Wayland and on X11, keeps its own YAML configuration, and implements
the parts of Kitty's protocol that full-screen applications actually use:
keyboard flags, mouse reporting, graphics, text sizing, notifications, progress
and hyperlinks.

![LexTerm's text rendering options: faces, every underline style, colours, Unicode fallback, ligatures and 3x/2x headings](lexell/docs/lexterm/lexterm-text-options.png)

The screenshot is produced by [`lexell/tools/lexterm_text_demo.py`](lexell/tools/lexterm_text_demo.py).
It exercises the renderer rather than a mock: regular, bold, italic and
bold-italic faces, dim, single/double/curly/dotted/dashed and coloured
underlines, strike, reverse, 16/256/truecolour, combining marks, ligatures,
emoji, CJK, Arabic, Devanagari, and Kitty OSC 66 H1/H2 text sizing.

## What it does

- **Tabs, not splits.** One OS window, one tab bar, one PTY per tab.
  `Ctrl+Shift+T` opens a tab, `Ctrl+Shift+Q` closes it, `Ctrl+Tab` switches.
- **A real terminal.** UTF-8, combining marks and wide characters, scroll
  regions, alternate screen, SGR, 10 000 lines of scrollback, reflow on resize,
  selection, clipboard and bracketed paste.
- **Kitty keyboard protocol.** Disambiguate, event types, alternate keys,
  all-keys-as-escape-codes and text flags; push/pop/set/query per screen.
- **Kitty graphics.** Direct, file, temporary-file and shared-memory
  transmission; PNG/RGB/RGBA/indexed images; zlib; placements, source and
  destination rectangles, pixel offsets, z-order, cursor movement, relative
  placements, Unicode placeholders and frame composition/animation control.
- **Kitty text sizing (OSC 66).** H1/H2-style scaled runs are real grid
  objects: they scroll, are erased and selected with their cells, and render
  through on-demand font sizes.
- **Notifications, progress and links.** OSC 99 title/body/buttons with reports over
  D-Bus, OSC 9;4 progress in the tab bar, OSC 8 hyperlinks (`Ctrl+Click` opens
  with `SDL_OpenURL`), OSC 52 clipboard read/write (`LEXTERM_CLIPBOARD_READ=0`
  disables queries), OSC 4/10/11/12 dynamic colors (`104`/`110`/`111`/`112`
  resets), OSC 22 mouse pointer shapes, and OSC 133 prompt marks.
- **Mouse and terminal modes.** SGR (`?1006`) and SGR-pixel (`?1016`) press,
  drag, motion and wheel reporting; Shift overrides an application's mouse mode
  for local selection; DEC `?2026` synchronized output, `?1004` focus reporting,
  `?12`/`DECSCUSR` cursor blinking, `DECRPM` mode queries, `XTVERSION`,
  `CSI 14/16/18 t` size queries, and visual bell flash.
- **Text rendering.** Pure-Lexell `tui_ttf` font engine (`tui_ttf` +
  `tui_ttf_cff` + `tui_ttf_cbdt`): analytic coverage, sRGB-correct blending,
  quarter-pixel glyph caches, light geometric hinting, TrueType, OpenType/CFF,
  `.ttc`/`.otc` collections, real bold/italic faces, a configurable fallback
  chain, `CBDT`/`CBLC` colour emoji and HarfBuzz shaping for non-ASCII runs,
  with no external rasterizer. Box Drawing (`U+2500..U+257F`), Block Elements
  (`U+2580..U+259F`), and Braille Patterns (`U+2800..U+28FF`) render
  procedurally at cell boundaries via [`lexterm_box.lxl`](lexell/cmd/lexterm_box.lxl)
  so lines join cleanly without font-fallback or overshoot seams.

## Build and run

LexTerm needs SDL3, zlib and libharfbuzz at runtime (a Vulkan-capable GPU driver
is used automatically via `SDL_GPU` when available, with an automatic
`SDL_Renderer`/software fallback for VMs and headless X11/VNC). From the
repository root:

```sh
./lexell/tools/build_lexterm.sh
./lexell/cmd/out/lexterm
./lexell/tools/lexterm_smoke.sh          # both SDL drivers
```

`lexterm_smoke.sh` opens a tiny shell with the Wayland and X11 drivers. A bare
Xorg session needs a console login; starting Xorg from a Wayland login is
refused by the system's `Xorg.wrap`.

For a per-user install (`~/.local/bin/lexterm`, a desktop entry, terminfo and
an example config):

```sh
./lexell/tools/install_lexterm.sh
```

`PREFIX` overrides the install root and `TERMINFO` the terminfo directory.
The installer copies LexTerm, its desktop entry, terminfo and example config;
it does not install the system libraries above. `lexterm --version` reports
the release.

### Runtime dependencies

The binary is dynamically linked. Its direct shared-library dependencies are:

```text
libSDL3.so.0        window, Wayland/X11, input, and SDL_GPU (Vulkan)
libz.so.1           zlib decompression (Kitty graphics and PNG emoji strikes)
libharfbuzz.so.0    shaping for non-ASCII runs
libc.so.6, libm.so.6
```

The loader also pulls in SDL3's and HarfBuzz's own dependencies (X11/xcb,
libpng, glib, graphite2, freetype via harfbuzz, brotli, and so on). Check the exact set with:

```sh
ldd ./lexell/cmd/out/lexterm
```

Building needs the development packages (the unversioned `.so` linker names)
for SDL3, zlib and HarfBuzz, plus the Lexell compiler (and `glslc` + `spirv-val`
only when regenerating `lexell/cmd/lexterm_shaders.lxl`). No C headers
are used by LexTerm's FFI, but the linker still needs those libraries.

No exact versions are pinned. The runtime contract is the shared-library
soname plus the APIs LexTerm calls:

| Library | Tested here | Practical requirement |
|---|---|---|
| SDL3 | 3.4.22 | SDL 3.2 or newer (`SDL_GetWindowSizeInPixels`, `SDL_GPU*`, SDL3 event structs) |
| zlib | 1.3.x | `libz.so.1` (`inflate*`, `deflate*`, `crc32`) |
| HarfBuzz | 15.2.0 | The stable `hb_*` shaping API, soname 0 |
| Vulkan | driver-provided | Optional: Vulkan 1.0+ for `SDL_GPU` SPIR-V hardware rendering; falls back to `SDL_Renderer`/software when absent |

There is no runtime version check beyond the loader's soname match. A library
with an incompatible ABI can load but produce wrong glyph metrics or crash;
a missing API fails at load or first call.

### Debian 12 (bookworm)

Bookworm has zlib, HarfBuzz 6.0 and Mesa, but **no SDL3
package**: SDL3 first appears in Debian 13 (trixie). Do not copy an
Arch-built LexTerm binary to Debian; build it there against bookworm's glibc.
SDL3 is the one component to build yourself:

```sh
sudo apt install build-essential cmake ninja-build pkg-config \
  zlib1g-dev libharfbuzz-dev libgl1-mesa-dev libegl1-mesa-dev \
  libx11-dev libxext-dev libxrandr-dev libxcursor-dev libxi-dev \
  libwayland-dev libxkbcommon-dev libdecor-0-dev wayland-protocols

git clone --depth 1 --branch release-3.4.22 \
  https://github.com/libsdl-org/SDL.git
cmake -S SDL -B SDL/build -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr/local \
  -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF -DSDL_ALSA=OFF -DSDL_PULSEAUDIO=OFF \
  -DSDL_KMSDRM=OFF
cmake --build SDL/build
sudo cmake --install SDL/build
sudo ldconfig
```

Then build LexTerm normally:

```sh
./lexell/compiler/build.sh          # if the compiler is not already built
./lexell/tools/build_lexterm.sh
./lexell/cmd/out/lexterm
```

`zlib1g-dev` and `libharfbuzz-dev` are needed for linking; the runtime
packages are `zlib1g` and `libharfbuzz0b`. If the linker cannot find
the locally installed SDL3, add `-L/usr/local/lib` through your linker
environment or install SDL3 with `-DCMAKE_INSTALL_PREFIX=/usr`.

If a required shared library is absent, the process never reaches `main`:
the dynamic loader prints, for example,

```text
error while loading shared libraries: libSDL3.so.0: cannot open shared object
file: No such file or directory
```

and exits with status 127. The same applies to `libz` and
`libharfbuzz`. A missing
SDL video driver or display fails later in
`SDL_Init`/`SDL_CreateWindow` with
a `lexterm: ...` diagnostic and exit status 1. If `SDL_GPU` cannot initialize
(for example in a VM without Vulkan), LexTerm falls back to `SDL_Renderer` and
then SDL's `"software"` renderer (`LEXTERM_RENDERER=sdl|software` forces the
fallback). A missing configured font is
not fatal: LexTerm warns and falls back to the default monospace font; if no
usable monospace font exists it exits with `lexterm: no usable monospace font
found`.

## Configure it

The configuration is LexTerm's own, at `~/.config/lexterm/config.yaml`; it is
not `kitty.conf`. See
[`lexell/tools/lexterm.example.yaml`](lexell/tools/lexterm.example.yaml) for
the commented file. A small example:

```yaml
font:
  family: "JetBrains Mono"
  fallback: ["Noto Color Emoji", "Noto Sans Symbols 2", "Noto Sans CJK SC",
             "Noto Sans Arabic", "Noto Sans Devanagari"]
  size: 14
  line_height: 0          # 0 = the face's own line height

window:
  padding: 8
  vsync: false            # true caps redraws to the display refresh

colors:
  background: "#1e1e2e"
  foreground: "#cdd6f4"
  cursor: "#f5e0dc"
  selection: "#45475a"

shell:
  program: ""             # "" = $SHELL

scrollback: 10000
tabs:
  bar: auto               # auto | always | never
progress: true
bell: true
```

Colours must be quoted: in YAML an unquoted `#` starts a comment. A shorter
palette leaves the remaining ANSI slots at their defaults. `font.file`
overrides `font.family`; `font.variation` is parsed and reserved (variation axes
are not yet applied by the pure-Lexell rasterizer). `window.vsync` defaults to `false` because compositor FIFO
can otherwise cap a terminal's redraws.

The child gets `TERM=xterm-256color` by default, so applications work
without an install. `lexell/tools/install_lexterm_terminfo.sh` installs an
`xterm-lexterm` entry; set `LEXTERM_TERM=xterm-lexterm` to select it.

## Keys

| Key | Does |
|---|---|
| `Ctrl+Shift+T` | new tab |
| `Ctrl+Shift+Q`, `Ctrl+Shift+W` | close tab |
| `Ctrl+Tab`, `Ctrl+Shift+Tab` | next / previous tab |
| `Ctrl+Plus`, `Ctrl+Minus`, `Ctrl+0`, keypad `+`/`-` | change font size |
| `Ctrl+Shift+Backspace` | reset font size |
| `Ctrl+Shift+A` | select all |
| `Ctrl+Shift+C` | copy selection |
| `Ctrl+Shift+V` | paste |
| `Shift+PageUp/PageDown/Home/End` | scrollback |
| drag, double-click, triple-click | select text, a word or a line |
| `Ctrl+Click` | open an `OSC 8` hyperlink (`http://`, `https://`, `file://`, `mailto:`) |
| wheel | scroll; `Shift+wheel` when the application has mouse reporting on |

Mouse selection is local unless the application has enabled mouse reporting;
hold Shift to select in that case.

## How it is built

LexTerm is deliberately small in its module boundaries:

| File | Purpose |
|---|---|
| [`lexell/cmd/lexterm.lxl`](lexell/cmd/lexterm.lxl) | SDL3 platform, event loop, glyph atlas, `sdlgpu` renderer, tabs and input |
| [`lexell/cmd/lexterm_shaders.lxl`](lexell/cmd/lexterm_shaders.lxl) | Precompiled, validated SPIR-V shaders (generated by `lexell/tools/gen_lexterm_shaders.py`) |
| [`lexell/lib/sdlgpu.lxl`](lexell/lib/sdlgpu.lxl) | Pure-Lexell SDL3 GPU API (`SDL_GPU*`) RAII wrapper |
| [`lexell/lib/lexterm_pty.lxl`](lexell/lib/lexterm_pty.lxl) | `posix_openpt` + `posix_spawn` with a controlling tty |
| [`lexell/lib/lexterm_vt.lxl`](lexell/lib/lexterm_vt.lxl) | UTF-8, VT/CSI/OSC parser, screen, alt screen, scrollback and OSC 66 runs |
| [`lexell/lib/lexterm_font.lxl`](lexell/lib/lexterm_font.lxl) | Pure-Lexell `tui_ttf` face/FontSet loader, styles, fallbacks and metrics |
| [`lexell/lib/lexterm_shape.lxl`](lexell/lib/lexterm_shape.lxl) | HarfBuzz shaping of non-ASCII runs |
| [`lexell/lib/lexterm_gfx.lxl`](lexell/lib/lexterm_gfx.lxl) | Kitty graphics store, transmissions and placements |
| [`lexell/lib/lexterm_notify.lxl`](lexell/lib/lexterm_notify.lxl) | OSC 99 parsing, chunking and D-Bus delivery |
| [`lexell/lib/lexterm_config.lxl`](lexell/lib/lexterm_config.lxl) | YAML config loader, defaults, warnings and errors |
| [`lexell/lib/tui_ttf.lxl`](lexell/lib/tui_ttf.lxl), [`tui_ttf_cff.lxl`](lexell/lib/tui_ttf_cff.lxl), [`tui_ttf_cbdt.lxl`](lexell/lib/tui_ttf_cbdt.lxl) | Pure-Lexell TrueType, CFF/OTF, TTC and CBDT/CBLC parser and analytic rasterizer |
| [`lexell/lib/raster.lxl`](lexell/lib/raster.lxl), [`lexell/lib/srgb.lxl`](lexell/lib/srgb.lxl) | Shared path rasterizer and sRGB blending |
| [`lexell/design/lexterm.md`](lexell/design/lexterm.md) | Decisions, module interfaces and the full status/limits |

Rendering is damage-gated: only dirty cells and overlays are rebuilt. Bidi
scans are skipped until RTL text appears, and OSC 66/placeholder scans are
skipped when there are none. The glyph atlas is keyed by face and font size,
so scaled text does not reuse a normal-size glyph. With `window.vsync: false`,
the event loop redraws as soon as input or PTY output arrives instead of
waiting for a display refresh.

## Status

Version 0.2.0 is a working terminal. Verified on this machine:

- Hyprland/Wayland and the SDL X11 driver (X11 through XWayland).
- `htop`, `nvim`, shells and full-screen TUI applications.
- Tabs, resize → `stty size`, scrollback, selection/copy/paste and mouse.
- Kitty keyboard flags, graphics and Unicode placeholders, OSC 66, OSC 99,
  OSC 9;4, OSC 8 and styled underlines.
- Pure-Lexell `tui_ttf` renderer (TrueType, CFF/OTF, `.ttc`, and `CBDT`/`CBLC` colour emoji).
- The terminal, PTY, font, config, graphics, notification, shaping and bidi
  test suites; `lexterm_smoke.sh` passes both SDL drivers.

Known limits: bare Xorg still needs a console session; reflow is line-granular
(soft wraps are not remembered); bidi is a compact RTL-run reversal, not full
UBA; OpenType `font.variation` axes are not yet applied without FreeType; relative graphics placement
chains are limited to 16; OSC 99 uses the `gdbus` command-line client; SVG
still uses its own even-odd filler rather than `raster`; SIMD is not used.
Full-screen redraw cost is the next performance target, after an even-odd
mode for `raster` and bare-Xorg validation.

## Test it

```sh
./lexell/tools/lexterm_smoke.sh
python3 lexell/lib/run_tests.py -j 4
python3 lexell/lib/run_tests.py -j 4 lexterm_vt lexterm_font lexterm_config
```

The terminal tests drive the VT and PTY directly. The smoke script builds the
terminal, opens it with both SDL drivers, prints a frame and checks the
process exits cleanly.
