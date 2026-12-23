# LexDesk

> **Status:** LexDesk/LexOS boots through the native framebuffer login manager
> (`lexlogin`) into an unprivileged, sandboxed user session (`uid=1000` by
> default) with kernel/LexFS DAC enforcement, `/dev/*` lockdown, and
> two-layer display IPC authentication (`SO_PEERCRED` + session token). See
> [Security and remaining notes](#security-and-remaining-notes).

**A native tiling desktop for LexellKernel — no SDL, Vulkan, X11 or Wayland.**

LexDesk is the desktop environment in [LexOS](#lexos), the bootable
UEFI/GPT distribution built from [LexellKernel](LEXKERNEL.md). It turns up to
four framebuffers (`/dev/fb0` .. `/dev/fb3`) and Ring-3 PS/2 + USB HID input
(`/dev/ps2raw` + `/run/lexinput.sock`) into a complete tiling desktop: a 5-slot
28 px **LexBar**, keyboard-driven **workspaces 1–9** plus ephemeral workspaces
(`E10..E15`), per-workspace tiling/scrolling/master/group layouts, 9 WCAG AAA
unified palettes with QOI wallpapers, a live-indexed **Omni-Palette**, an
authenticated **Lock Screen**, and native **LexUI** applications (Taskman, LXA
Agent, Htop) rendered through the same pure-Lexell SDF rasterizer.

![LexDesk desktop with Tokyo Night QOI wallpaper, 5-slot LexBar, and unprivileged terminal running id, uname -a, and eza](lexell/docs/lexdesk/lexdesk-desktop.png)

## What it does

- **Native framebuffer desktop, zero display server.** `lexui-host --desk`
  reads Ring-3 PS/2 raw bytes from `/dev/ps2raw` (decoded by `ps2_decode.lxl`)
  and USB HID events from `/run/lexinput.sock` (`xhci_drv --desktop-input`),
  maps `/dev/fb0..3` write-combined, and paints through the zero-clone
  pure-Lexell dirty-tile SDF rasterizer (`lexui/host/fb_raster.lxl`). There is
  no SDL, Vulkan, X11 or Wayland layer.
- **Precision 5-slot LexBar & popups.** The 28 px bar (`top` or `bottom`,
  toggleable via `Super+Shift+Space`) shows workspace pills `1..9` plus active
  ephemeral workspaces (`E10..E15`), a clickable layout-mode chip
  (`[DWN|SCR|MST|FLT|MON]`), the focused title with live kernel WLM QoS
  (`SYS|SLA|INT|BG`) and sandbox trust (`SBX|PRIV|UNSBX`) badges, a centered
  clock with Calendar popup, live 1 Hz SDF vector CPU/RAM micro-sparklines,
  anchored telemetry/display/network/power popups, and localized dirty-tile
  OSD pills and notification toasts (`lexui-ctl notify`). Each monitor head
  renders its own LexBar.
- **Unified themes & QOI wallpapers.** Nine WCAG AAA (`>= 7:1`) palettes
  (`tokyo-night` default, `catppuccin`, `catppuccin-latte`, `rose-pine`,
  `gruvbox`, `everforest`, `nord`, `matte-black`, `flexoki-light`) plus custom
  `colors.toml` themes propagate atomically across LexBar, 45° gradient active
  borders, terminals, menus, toasts, and connected LexUI apps in one frame,
  paired with pre-scaled QOI wallpapers (`Super+Ctrl+T` live Theme Picker,
  `Super+Ctrl+Space` wallpaper cycler, persisted in `~/.config/lexdesk/config.toml`).
- **Full per-workspace layout engine & cross-workspace moves.** Each workspace
  supports **Dwindle/BSP**, **Scrolling** column strip, **Master-Stack**,
  **Floating**, and **Monocle/Fullscreen** layouts (`Super+Alt+L` cycles), plus
  window groups (`Super+G`), gaps (`Super+Shift+Backspace`), centered
  single-window mode (`Super+Ctrl+Backspace`), Quake terminal (`Super+\``),
  Scratchpad (`Super+S`), ephemeral workspaces (`Super+Alt+N`), and
  non-destructive moving of any terminal or LexUI app across workspaces
  (`Super+Shift+1..9` / `Super+Ctrl+Shift+1..9`) and monitors
  (`Super+Alt+Comma/Period`).
- **Live-indexed Omni-Palette & tools.** `Super+Space` opens a fuzzy command
  palette indexing apps, open windows/terminals, live `NodeArena` headings
  inside running LexUI apps (`@`), themes (`#`), actions/layouts (`>`),
  workspaces (`:`), and declarative workspace manifests (`~/.config/lexdesk/layouts/*.toml`).
  `Super+K` opens a searchable keybindings cheatsheet; `Print` / `Super+Shift+S`
  saves pure-Lexell PNG screenshots (honoring `POLICY_SCREEN_CAPTURE_PROTECT`
  redaction); `Super+Ctrl+L` locks the screen over a pre-blurred dimmed
  backdrop authenticated via `lexlogin`'s private `socketpair` broker.
- **Multi-window LexUI compositor.** Taskman (`lexui_taskman`), LXA Agent
  (`lexui_lxa`), and Htop (`lexui_htop`) are LexUI clients that connect over the
  per-user authenticated socket (`/run/user/<uid>/lexui.sock`) with isolated
  per-client arenas and render into the same host SDF pipeline below the 28 px
  LexBar—tiled alongside PTY terminals or floating (`Super+V`) with decorated
  titlebars (`INT`/`SBX` trust badges, `[^][+][x]` buttons), 45° active border
  gradients, SDF drop shadows, drag-move, edge/corner resize, z-order clipping
  and monocle (`Super+F`).
- **Independent multi-head & live CRTC mode changes.** Up to four UEFI GOP
  framebuffers (`/dev/fb0..3`) render independent per-monitor tile trees at each
  head's native resolution, and a DP 1.4 MST `LexLPAR` appliance built in-repo
  via `scripts/build_mst_appliance.sh` publishes linear scanout buffers through
  `/dev/lexlink0` with live hot-attach, runtime CRTC mode changes, and head
  detach without restarting terminals or apps.
- **Multi-user sessions & security boundary.** `lexlogin` authenticates users
  against salted PBKDF2-HMAC-SHA256 `/etc/shadow` (or `--autologin <user>` for
  dev/test images), starts `lexui-host --desk` with privilege separation (pre-opening
  display/input FDs with `O_CLOEXEC`, then dropping to the user's UID/GID,
  clearing all capabilities, and enabling `PR_SET_NO_NEW_PRIVS` + syscall
  sandboxing), and authenticates every display client via kernel `SO_PEERCRED`
  and a CSPRNG `OP_AUTH_HELLO` session token.

## Screenshots

All screenshots are live `1280×800×32` framebuffer captures from a 512 MiB
LexOS desktop image booted under QEMU/KVM with OVMF into an unprivileged
`uid=1000` sandboxed session.

### Desktop, 5-slot LexBar & Tokyo Night wallpaper

The initial workspace opens a PTY terminal framed by Tokyo Night QOI wallpaper
in the outer/inner gaps and a 45° active border gradient. The 5-slot LexBar
displays workspaces `1..9`, the layout-mode chip (`[DWN]`), focused title with
live kernel WLM QoS (`INT`) and sandbox trust (`SBX`) badges, centered clock,
1 Hz SDF vector CPU/RAM micro-sparkline, display geometry, session user, and
Power menu button.

![LexDesk desktop showing Tokyo Night wallpaper, 5-slot LexBar with sparkline and INT/SBX badges, and terminal running id, uname -a, and eza](lexell/docs/lexdesk/lexdesk-desktop.png)

### Split terminal panes, `htop` & `OP_NOTIFY` toasts (`Super+Enter`)

`Super+Enter` tiles a new PTY pane beside the active terminal (here running TUI
`htop` on the right), while `lexui-ctl notify` delivers localized top-right
toast notifications with a countdown progress bar over the compositor without
full-screen repaints.

![LexDesk split terminal with TUI htop in the right pane and an OP_NOTIFY toast notification in the top-right corner](lexell/docs/lexdesk/lexdesk-split-htop.png)

### Multi-window compositor: tiled Taskman & floating Htop (`Super+T`, `Super+V`)

LexUI clients run in isolated per-client arenas and composite side-by-side with
PTY terminals or float freely (`Super+V`) with decorated titlebars, live
`INT`/`SBX` trust badges, SDF drop shadows, drag-move, and edge/corner resize.
Here the terminal (left) and tiled Taskman (right, live CPU/Mem cards and 30 s
vector graphs) sit behind a floating graphical Htop window.

![Multi-window LexDesk compositor with terminal, tiled Taskman, and floating decorated LexUI Htop](lexell/docs/lexdesk/lexdesk-taskman.png)

### Live-indexed Omni-Palette (`Super+Space`)

`Super+Space` opens a fuzzy command palette live-indexing open `INT/SBX`
windows, PTY terminals, internal `NodeArena` headings (`@`), built-in GUI apps
and CLI tools (`BIN`), all 9 themes + Theme Picker (`#`), layouts/actions
(`>`), and workspaces (`:`).

![LexDesk live-indexed Omni-Palette showing open INT/SBX windows, PTYs, apps, and CLI tools](lexell/docs/lexdesk/lexdesk-launcher.png)

### Atomic live theme switching (`Super+Ctrl+T` — Flexoki Light)

Picking a theme in the live Theme Picker (or Omni-Palette) atomically switches
the QOI wallpaper, LexBar, borders, terminals, and every connected LexUI app in
one frame via `upSurfaceTheme`—here switching the entire desktop and tiled
graphical Htop from dark Tokyo Night to WCAG AAA **Flexoki Light**.

![LexDesk and LexUI Htop switched live to Flexoki Light theme with light QOI wallpaper](lexell/docs/lexdesk/lexdesk-htop.png)

### Searchable Keybindings Cheatsheet (`Super+K`)

`Super+K` opens a live-filterable, scrollable keybindings cheatsheet grouped by
Windows & Focus, Layouts, Workspaces & Moves, Overlays & Tools, and Appearance
& System.

![LexDesk searchable Keybindings Cheatsheet overlay](lexell/docs/lexdesk/lexdesk-cheatsheet.png)

### Privilege-separated Lock Screen (`Super+Ctrl+L`)

`Super+Ctrl+L` (or idle timeout unless Stay-Awake `Super+Ctrl+I` is enabled)
locks the session over a pre-blurred dimmed copy of the active wallpaper with
SDF password-mask dots, verifying credentials over a private `socketpair`
(`--auth-fd 3`) to root-owned `lexlogin` so `lexui-host` never reads
`/etc/shadow`.

![LexDesk authenticated Lock Screen over pre-blurred Tokyo Night wallpaper](lexell/docs/lexdesk/lexdesk-lock.png)

## Build and boot

From the repository root:

```sh
# Build the compiler if this checkout has no built lxlc yet
./lexell/compiler/build.sh

export LEXELLC="$PWD/lexell/compiler/out/lxlc"
export LXL_LIB="$PWD/lexell/lib"

# Build a 512 MiB LexOS desktop image (rootless: FAT32 via make_fat32_esp.py,
# ext4 via mke2fs -d, GPT via sfdisk)
bash lexell/kernel-poc/scripts/build_lexos_image.sh \
  --size 512M --mode desktop --resolution 1280x800x32 \
  --out /tmp/lexos.img
bash lexell/kernel-poc/scripts/build_lexos_image.sh --check --out /tmp/lexos.img
```

Write the image to a USB stick (replace `/dev/sdX` with the whole stick, not a
partition):

```sh
sudo dd if=/tmp/lexos.img of=/dev/sdX bs=4M status=progress conv=fsync
```

Boot a physical x86-64 UEFI machine or QEMU/OVMF from the stick. Limine offers
three entries: **LexOS Desktop** (`lexinit desktop`), **LexOS Headless Server**
(`lexinit server`) and **LexOS Recovery Shell** (`lexinit recovery`).

The image builder compiles the kernel, `lexinit`, `lexfsd`, drivers, the Lexell
BusyBox port, the Lexell commands and this branch's LexUI apps from source.
`--check` verifies the GPT layout, `e2fsck -fn` on `LexOSRoot`, `fsck.fat -n`
on both FAT partitions (`EFI System` and `LEXCFG`) and the required rootfs
binaries.

Run the live desktop gate from `lexell/kernel-poc`:

```sh
python3 tests/test_kvm_lexdesk.py             # unprivileged boot, OCR/pixels, clean ACPI poweroff
python3 tests/test_kvm_lexdesk_windows.py     # tiled + floating + monocle multi-window compositor
python3 tests/test_kvm_lexdesk_themes.py      # unified colors.toml themes, live Taskman theme switch & QOI wallpapers
python3 tests/test_kvm_lexdesk_layouts.py     # Dwindle/Scroll/Master/Groups/Quake/Scratchpad, cross-WS moves & WLM/SBX badges
python3 tests/test_kvm_lexdesk_chrome.py      # 5-slot LexBar, sparklines, Omni-Palette, OP_NOTIFY toasts & PNG screenshots
python3 tests/test_kvm_lexdesk_milestone_d.py # authenticated lock screen broker, idle/stay-awake, ephemeral WS & manifests
python3 tests/test_kvm_lexdesk_multihead.py   # independent dual GOP heads + live CRTC mode-change & detach
python3 tests/test_kvm_lexdesk_security.py    # interactive lexlogin greeter, sandbox, DAC & display auth
python3 tests/test_kvm_kernel_security.py     # kernel/LexFS multi-user creds, DAC, sandbox & SO_PEERCRED
python3 tests/test_mst_appliance.py           # deterministic MST initrd, kconfig, lexvmm bridge & PID-1 boot
python3 tests/test_kvm_lexdesk_usb_input.py   # USB HID keyboard/mouse path
```

## Keybindings

`Super` is either the Meta/Super key or `Alt+Shift`.

| Keys | Action |
|---|---|
| `Super+Enter` | Spawn/split terminal (auto-dwindle / new Scroll column / Master stack) |
| `Super+Space` / `Super+Alt+Space` | Toggle live-indexed Omni-Palette (`@`/`#`/`>`/`:`) / Fuzzy App Launcher |
| `Super+K` | Toggle searchable Keybindings Cheatsheet |
| `Super+T` / `Super+A` | Launch Taskman (`lexui_taskman`) / LXA (`lexui_lxa`) |
| `Super+Alt+L` | Cycle workspace layout (`Dwindle -> Scroll -> Master -> Floating -> Monocle`) |
| `Super+Alt+J` / `Super+Backslash` | Flip split orientation / Master orientation / column stacking |
| `Super+V` / `Super+O` | Toggle floating (`Super+V`) / float & pin across workspaces (`Super+O`) |
| `Super+F` / `Super+Alt+F` | Toggle monocle (`Super+F`) / true fullscreen hiding LexBar (`Super+Alt+F`) |
| `Super+G` / `Super+Alt+G` / `Super+Alt+Tab` | Toggle window group (22 pt groupbar) / absorb neighbor / cycle group tab |
| `Super+S` / `Super+Alt+S` / `Super+\`` | Toggle Scratchpad / stow to Scratchpad / toggle Quake terminal |
| `Super+H/J/K/L` (or Arrow keys) | Geometric directional focus (Left/Down/Up/Right; pans Scroll columns) |
| `Super+Shift+H/J/K/L` (or Shift+Arrows) | Geometric window swap (`Super+Shift+Enter` swaps with Master) |
| `Super+-` / `Super+=` | Resize split ratio, Master ratio, or Scroll column width (`1/3..full`) |
| `Super+1..9` / `Super+Tab` | Switch workspace / cycle occupied workspaces (`Super+Alt+N` new ephemeral WS) |
| `Super+Shift+1..9` / `Super+Ctrl+Shift+1..9` | Move focused window/terminal to workspace `N` (follow / silent) |
| `Super+Comma` / `Super+Period` | Move monitor focus left/right across connected heads |
| `Super+Shift+Comma/Period` / `Super+Alt+Comma/Period` | Swap workspaces across monitors / move focused window to neighbor monitor |
| `Super+Ctrl+T` / `Super+Ctrl+Space` | Live Theme Picker / Cycle QOI wallpaper |
| `Super+Shift+Backspace` / `Super+Ctrl+Backspace` | Toggle gaps / Toggle centered single-window mode |
| `Super+Shift+Space` | Toggle LexBar visibility |
| `Print` / `Super+Shift+S` | Save fullscreen / focused-window PNG screenshot to `~/Pictures/` |
| `Super+N` / `Super+Ctrl+Shift+N` / `Super+Ctrl+D` | Dismiss toast / Dismiss all toasts / Toggle Do Not Disturb (`DND`) |
| `Super+Ctrl+L` / `Super+Ctrl+I` / `Super+Escape` | Lock screen / Toggle Stay-Awake / Session & Power popup |
| `Super+W` / `Super+Q` | Close focused LexUI window or terminal tile |

Terminal conveniences: `Ctrl+Shift+H/J` split, `Ctrl+Shift+N/P` focus,
`Ctrl+Shift+T` new tab, `Ctrl+Shift+Q/W` close, `Ctrl+Tab` /
`Ctrl+Shift+Tab` switch tabs, and `Ctrl+=` / `Ctrl+-` / `Ctrl+0` font size.

## LexOS

LexOS is the bootable image behind LexDesk:

| Partition | Size | Filesystem | Contents |
|---|---|---|---|
| 1 `EFI System` | 64 MiB | FAT32 | Limine `BOOTX64.EFI`, `boot/{limine.conf,kernel.elf,lexinit.elf,lexfsd.elf,initrd.tar}` |
| 2 `LexOSRoot` | rest of image (512 MiB image: 430 MiB) | ext4 4 KiB journaled | `/usr/bin`, `/bin`, `/usr/lib/lexell/lib`, `/etc/lexos.yaml`, `/home/lex`, fonts, `/var/lexcas` |
| 3 `LEXCFG` | 16 MiB | FAT32 | editable `lexos.conf` / `lexplex.conf` config partition |

`lexinit` is a pure-Lexell static PID 1. In desktop mode it starts the drivers,
mounts `LexOSRoot`, starts `lexplex` and launches `lexlogin` (native framebuffer
greeter or `--autologin <user>`), which sets up `/run/user/<uid>` and spawns
privilege-separated `lexui-host --desk`; on ACPI power-button press it signals
children, runs `lexpoweroff`, and powers off via ACPI S5. `lexpkg` manages
immutable LexCAS packages under `/var/lexcas`.

The rootfs ships the Lexell BusyBox port (`/usr/bin/busybox` with `/bin`
applets hard-linked), `mini_sh`, `lxlc`, the Lexell stdlib, Lexell commands
including `eza`, `htop`, `zoxide`, `lxa`, `lexdb`, `sqlsh`, `sqlstudio`,
`psql`, `httpd`, `jq`, `cmark`, `lexctl`, `lexrun`, `lexplex` and `lexpkg`,
plus native LexUI apps `lexui-host`, `lexui-ctl`, `lexui_taskman`, `lexui_lxa`
and `lexui_htop`.

```mermaid
flowchart LR
    input["Ring-3 Input<br/>/dev/ps2raw + /run/lexinput.sock"] --> desk["LexDesk<br/>lexui-host --desk"]
    desk --> bar["5-slot 28 px LexBar<br/>WS 1..9 / E10..E15 · Sparklines · Popups"]
    desk --> term["PTY terminals<br/>mini_sh / BusyBox ash"]
    desk --> apps["LexUI apps<br/>Taskman · LXA · Htop"]
    desk --> fb0["/dev/fb0 .. /dev/fb3<br/>write-combined GOP heads"]
    apps -. "/run/user/<uid>/lexui.sock<br/>SO_PEERCRED + token" .-> desk
    login["lexlogin<br/>PBKDF2 auth broker"] -. "private socketpair<br/>--auth-fd 3" .-> desk
    mst["modeset_helper<br/>DP 1.4 MST micro-VM"] -. "/dev/lexlink0" .-> desk
    fb0 --> screen["framebuffer<br/>dirty-tile SDF rasterizer"]
```

## Multi-head and DP MST

- Each UEFI GOP head gets its own `/dev/fbN`, LexBar, dirty-tile raster state
  and default workspace (`1` on `fb0`, `2` on `fb1`, …). `Super+Comma/Period`
  moves focus between monitors; `Super+Shift+Comma/Period` moves the focused
  workspace to the neighboring monitor.
- For single-cable USB4 / DisplayPort MST hubs, `lexinit` can spawn a tiny
  headless Linux `LexLPAR` appliance with the Radeon iGPU passed through via
  LexVFIO. `modeset_helper` sets up both CRTCs, allocates linear scanout
  buffers and publishes their host-physical addresses on `/dev/lexlink0`;
  LexDesk maps them write-combined and hot-attaches the new heads without
  restarting running terminals or apps. Ring 0 contains no GPU or modeset code.
  The simulator (`modeset_helper --simulate --once`) is covered by the
  multi-head KVM gate.

## Security and remaining notes

- **Multi-user sessions, DAC & display auth (implemented).** Desktop images
  boot via `lexlogin` (`--require-login` for interactive framebuffer login
  against salted PBKDF2-HMAC-SHA256 `/etc/shadow`, or `--autologin lex` for
  dev/test images; `root` login is locked in `/etc/shadow` by default). The
  kernel and `lexfsd` enforce Unix UID/GID/mode/sticky permissions, `/dev/*`
  access control, `PR_SET_NO_NEW_PRIVS`, and per-process syscall sandboxing.
  `lexui-host --desk` drops to the session user with zero capabilities after
  acquiring `O_CLOEXEC` display/input FDs, binds `/run/user/<uid>/lexui.sock`
  (`0600`), and requires both kernel `SO_PEERCRED` UID matching and a
  constant-time `OP_AUTH_HELLO` session token.
- **Multi-window compositor & independent multi-head (implemented).** LexUI
  apps run in isolated per-client arenas and composite as tiled or floating
  (`Super+V`) decorated windows with drag-move, edge-resize, z-order clipping,
  and monocle (`Super+F`) below the 28 px LexBar. Each monitor head renders its
  own independent tile tree and supports live runtime CRTC mode changes and
  detach via `/dev/lexlink0` and `FBIOPUT_VSCREENINFO`.
- **Static core binaries & zero-`.so` initrd (implemented).** All 27 core boot,
  OS, shell (`busybox`), compiler (`lxlc`), desktop (`lexlogin`, `lexui-host`,
  `lexui_taskman`, `lexui_htop`, `sqlstudio`, `lexui-ctl`), driver, and CLI
  binaries are verified static ELFs (`0 PT_INTERP`), `libz.so.1` is replaced by
  pure-Lexell `zlib.lxl`, and `initrd.tar` carries zero `.so` / `ld-linux*`
  files (~280 KiB). Five optional partition-2 apps linking external C libraries
  (`lexdb`, `lexplex`, `sqlsh` using `libzstd.so.1`/`libsqlite3.so.0`; `lxa`,
  `lexui_lxa` using `libsqlite3.so.0`) copy their minimal `.so` closure into
  `/usr/lib` on `LexOSRoot`; after mounting `/mnt`, `lexinit` stages
  `/mnt/lib64/ld-linux-x86-64.so.2` into root VFS (`0755`) and symlinks
  `/usr/{lib,bin,share}` to `/mnt/usr/...` so all dynamic partition-2 apps
  launch cleanly while keeping `initrd.tar` 100% static.
- **Reproducible DP 1.4 MST appliance builder (implemented).**
  `lexell/kernel-poc/configs/mst_amdgpu.config` and
  `scripts/build_mst_appliance.sh` build a deterministic static PID-1
  `modeset_helper` initramfs (`mst-initrd.cpio.gz`) and minimal `drm/amdgpu`
  kernel (`mst-vmlinuz`, bundled via `build_lexos_image.sh --with-mst-appliance`).
  Building `mst-vmlinuz` from Linux source requires standard kbuild tools
  (including `bc`); in-repo CI verifies deterministic initramfs generation,
  live QEMU PID-1 boot, `lexvmm --lpar` COM2 LexLink bridging, and
  `modeset_helper --simulate*`.
- **Package signing (implemented).** `lexpkg` supports mandatory post-quantum
  bundle signing via `lexpkg keygen`, `lexpkg sign`, and
  `lexpkg install --pubkey <pub> --require-signed` using `crypto_hybrid`
  (`hybrid-pqc` = `Ed25519 + ML-DSA-87` default; `cnsa2-strict` =
  `ML-DSA-87 + SHA-384` optional; context `lexpkg.bundle.v1`). Signatures bind
  the canonical manifest and all regular-file chunk hashes; legacy `0x01`
  Ed25519-only signatures are unconditionally rejected. Unsigned installs remain
  supported when neither `--pubkey` nor `--require-signed` is passed.

## More documentation

- [LexOS & LexDesk technical reference](lexell/kernel-poc/docs/LEXDESK.md) —
  image layout, `lexinit`, `lexpkg`/LexCAS, `/dev/fb0`/`/dev/ps2raw`/`/run/lexinput.sock`/`/dev/lexlink0`,
  verification gates and implementation invariants.
- [LexKernel](LEXKERNEL.md) — the shared-nothing kernel underneath.
- [LexUI](lexui/README.md) — the native UI toolkit and app clients.
- [Taskman](TASKMAN.md), [lxa](LXA.md), [LexTerm](LEXTERM.md), [sqlsh](SQLSH.md).
