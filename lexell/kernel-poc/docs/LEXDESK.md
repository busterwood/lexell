# LexOS & LexDesk: Native Desktop on LexellKernel

> For a user-facing overview with screenshots, build/boot instructions and
> keybindings, see the top-level [LEXDESK.md](../../../LEXDESK.md). This page is
> the technical reference.

LexOS is a bootable UEFI/GPT image built from LexellKernel, a pure-Lexell PID 1
(`lexinit`), and the native `LexUI` desktop (`lexui-host --desk`, "LexDesk").
The desktop path has **no SDL, Vulkan, X11 or Wayland dependency**: it reads
PS/2 raw bytes from `/dev/ps2raw` (decoded in Ring 3 by `ps2_decode.lxl`) and
USB HID events from `/run/lexinput.sock`, writes `/dev/fb0` .. `/dev/fb3`
through write-combining mappings, and renders with the pure-Lexell tile-hash
SDF rasterizer. Multi-head GOP surfaces are supported natively, and DP 1.4 MST
hubs can be hot-attached through the `LexLink` display channel (`/dev/lexlink0`
+ `modeset_helper`).

## Image layout and boot flow

`lexell/kernel-poc/scripts/build_lexos_image.sh` builds the image completely
rootless (FAT32 via `make_fat32_esp.py`, ext4 via `mke2fs -d`, GPT via
`sfdisk`).

| Partition | Size | FS | Contents |
|---|---|---|---|
| 1 `EFI System` | 64 MiB | FAT32 | `EFI/BOOT/BOOTX64.EFI` (Limine), `boot/{limine.conf,kernel.elf,lexinit.elf,lexfsd.elf,initrd.tar}` |
| 2 `LexOSRoot` | rest (512 MiB image: LBA `133120`, `880640` sectors) | ext4 4 KiB journaled | `/usr/bin`, `/bin`, `/usr/lib/lexell/lib`, `/etc/lexos.yaml`, `/home/lex`, fonts, `/var/lexcas` |
| 3 `LEXCFG` | 16 MiB | FAT32 | `lexos.conf`, `lexplex.conf`, `README.txt` |

Limine entries: **LexOS Desktop** (`lexinit desktop`), **LexOS Headless
Server** (`lexinit server`), **LexOS Recovery Shell** (`lexinit recovery`).
Modules: `lexinit.elf` (mod0), `lexfsd.elf` with cmdline `lexfsd` (mod3), and
the generated `initrd.tar` with cmdline `initrd` (mod2 — 100% static, `0 .so` /
`0 ld-linux*`, carrying early-boot `xhci_drv`, `lexfsd`, and boot config). The
builder compiles the kernel with `build_and_run_qemu.sh --link-only --emit-obj`
(zero `gcc`), `lexinit.lxl` with `lxlc --native` (fallback `lexinit.c` via
`musl-gcc`), and `lexfsd`, drivers, `mini_sh`, `lexlogin`, and `lexpoweroff` as
static musl binaries. After mounting `LexOSRoot` at `/mnt`, `lexinit` stages
`/mnt/lib64/ld-linux-x86-64.so.2` into root VFS (`0755`) and symlinks
`/usr/{lib,bin,share}` to `/mnt/usr/...` so partition-2 dynamic ELFs (`lxa`,
`lexui_lxa`, `sqlsh`, `lexdb`, `lexplex`) run seamlessly while keeping
`initrd.tar` zero-`.so`.

### Build and validate

```bash
export LEXELLC="$PWD/lexell/compiler/out/lxlc"
export LXL_LIB="$PWD/lexell/lib"

bash lexell/kernel-poc/scripts/build_lexos_image.sh \
  --size 512M --mode desktop --resolution 1280x800x32 \
  --out /tmp/lexos.img

bash lexell/kernel-poc/scripts/build_lexos_image.sh --check --out /tmp/lexos.img
```

Useful options and overrides (see `--help`): `--kernel-elf`, `--lexfsd-elf`,
`--lexinit-elf`, `--initrd` (extra tar entries), `--rootfs-dir` (overlay),
`--lexcfg-conffile`, `--fbsim` (test-only second GOP aperture), `LEXOS_ARTIFACT_DIRS`, `SKIP_DEPS=1`, `MUSL_GCC`,
`LIMINE_EFI`, and `BUSYBOX_BIN`. `BUILD_DIR` can point at a temporary directory
so kernel build intermediates do not land in `lexell/kernel-poc/build/`.
`--check` verifies `sfdisk --verify`, GPT names, `e2fsck -fn` on partition 2,
`fsck.fat -n` on both FAT partitions, and required rootfs paths.

## PID 1: `lexinit`

`lexell/kernel-poc/userspace/lexinit.lxl` compiles to a static ELF with
`lxlc --native` (no `PT_INTERP`/`PT_DYNAMIC`). It reads `/etc/lexos.yaml`
(overridable with `LEXINIT_*` env vars for host tests) and resolves the mode
from `mode:` plus `lexos.mode=desktop|server` on the kernel cmdline (in `auto`,
`/dev/fb0` presence selects desktop).

```yaml
hostname: lexos
mode: desktop            # auto | desktop | server
keymap: us
font: /usr/share/fonts/JetBrainsMono/JetBrainsMonoNerdFont-Regular.ttf
font_size_px: 16
network:
  dhcp: true
services:
  - name: lexdesk
    cmd: /usr/bin/lexui-host --desk
    critical: true
    respawn: true
    qos: latency-sla
    enabled_in: [desktop]
```

- Optional `mst_kernel:`, `mst_initrd:` and `mst_vfio_bdf:` keys enable the
  headless `LexLPAR` DP 1.4 MST appliance in desktop mode. When both image
  paths exist and `/usr/bin/lexvmm` (or `/usr/bin/lexlpar`) is present,
  `lexinit` schedules a `QOS_BATCH_BG` `lexlpar` slot with
  `--lpar --qos batch-bg --kernel ... --initrd ... --vfio-bdf <bdf>`. The BDF is
  taken from `mst_vfio_bdf` or auto-detected from `/proc/pci` as the AMD Radeon
  (`vendor=1002`, class `0300xx`) iGPU; xHCI/USB4/NVMe/Ethernet are never
  passed to the appliance. The minimal `drm/amdgpu` kernel and static PID-1
  `modeset_helper` initrd are built reproducibly in-repo via
  `lexell/kernel-poc/scripts/build_mst_appliance.sh` (using
  `configs/mst_amdgpu.config`) and bundled with `--with-mst-appliance`;
  `lexinit` only spawns the appliance when those artifacts are present.
- Services can match PCI devices (`pci_class`, `pci_vendor_device`), be gated by
  `enabled_in`, and are respawned with backoff unless `respawn: false`.
- **Ring-3 supervision (`0` Ring-0 LOC):** Services may configure
  `watchdog_ms` (heartbeat path exposed via `LEXINIT_WATCHDOG_PATH`) for
  automatic `SIGTERM → SIGKILL → respawn` stall recovery, plus `max_restarts` /
  `restart_window_ms` crash-loop breaking. `lexinit` publishes atomic
  supervision snapshots to `/run/lexinit/status`, and pairs with a
  mutual-supervision sibling guardian (`lexinit --guardian` + `guardian.alert`),
  all verified by `test_lexdesk_lexinit.py`.
- A configured `lexfsd` service is skipped because the kernel already boots
  `lexfsd.elf` as mod3 owning `/mnt`; spawning another owner would duplicate the
  mount.
- `lexinit` sets `LXL_NO_PIDFD=1` (LexKernel has no `pidfd_open`) and writes
  `/run/lexos.mode` plus `/run/secrets` (`0700`).
- On ACPI power-button press, the kernel signals PID 1 with `SIGTERM`
  (`[core 0] acpi: power button pressed; signaling PID 1 (SIGTERM)`).
  `lexinit` logs the signal, sends `SIGTERM` (then `SIGKILL` after 2 s) to
  children, and runs `/bin/lexpoweroff` (fallback `/mnt/bin/lexpoweroff`)
  before exiting.
- `userspace/lexpoweroff.c` is a small **static** helper that invokes
  `SYS_REBOOT (169)` with `LINUX_REBOOT_MAGIC1/MAGIC2` and the poweroff/halt
  command; the kernel requires `CAP_SYS_MOUNT` and issues an ACPI S5 write.
  Static linking keeps the shutdown path independent of the dynamic initrd.

## Package management: `lexpkg`

`lexell/cmd/lexpkg.lxl` is the LexOS/LexCAS package manager (compiled by the
image builder into `/usr/bin/lexpkg`):

```bash
lexpkg [--root DIR] [--bindir DIR] install <bundle-dir|manifest.json>
lexpkg [--root DIR] [--bindir DIR] list
lexpkg [--root DIR] [--bindir DIR] remove <name>
lexpkg [--root DIR] [--bindir DIR] gc
```

A bundle directory contains `manifest.json` (`v: 1`, optional `name`,
`version`, `hash_alg` `sha256`/`sha384`, `entry`, `files` with `path`, `mode`,
optional `link`, optional chunks/hashes) and payload files. `install`
re-chunks files into 64 KiB LexCAS chunks under `/var/lexcas`, materializes an
immutable tree at `/var/lexcas/pkgs/<name>-<version>/`, records the package in
`installed.json`, and links `<bindir>/<name>` atomically (symlink, hardlink
fallback). `--root` defaults to `$LEXPKG_ROOT` or `/var/lexcas`; `--bindir`
defaults to `<root>/bin` (on a live LexOS image pass `--bindir /usr/local/bin`
or `/bin`). `remove` deletes the package tree/links; `gc` retains installed
manifests and restores bin links swept by LexCAS GC.

## Framebuffer and input interfaces

### `/dev/fb0` .. `/dev/fb3` and `/proc/fb`

- `boot/boot.S` iterates up to `MAX_FB_HEADS=4` Limine framebuffers into
  `BootInfo.fbHeads[4]` (`FbHeadInfo`: 32 bytes each) plus `fbCount`; legacy
  head-0 fields remain at their original offsets. The kernel mirrors each ready
  head into `CoreLocal.fbHeads` and `CoreLocal.fbCount`.
- Each active head is registered as `/dev/fb0` .. `/dev/fb3`; `FdEntry.targetIdx`
  stores the minor head index. `FBIOGET_VSCREENINFO`/`FBIOGET_FSCREENINFO`,
  `CAP_HW_VFIO`-gated WC `mmap`, and stats work identically on every ready head.
  Mapping head 0 sets `CoreFb.consoleOwned=1` (and all heads mark
  `FbHead.consoleOwned`) so kernel console text never scribbles over composited
  pixels.
- `/proc/fb` emits one line per active head:
  `0 LexGOP0 1280x800 pitch=5120 phys=0x...`, `1 LexGOP1 640x400 pitch=2560 phys=0x...`.
  The physical address is the Limine/HHDM address minus `hhdmBase`.
- `lexui/host/plat_lexkernel/platform.lxl` probes `/dev/fb0..3` at startup,
  builds `OutputHead` descriptors laid out left-to-right in virtual desktop
  coordinates, tracks global cursor X across `0..sum(width_i)-1` (clamping Y to
  the target head when crossing monitors), and exposes per-head geometry to the
  backend.
- `vk_backend.lxl` keeps one independent `fb_raster.RasterState` (32×32 dirty
  tile hash grid, pixels, dirty list) and WC mapping per connected head, and
  renders every head each frame with its own active workspace LexBar.

### `/dev/fb0` metadata (legacy description)

- Opened and mapped by `lexui/host/plat_lexkernel/vk_backend.lxl`. The kernel
  exposes Limine's BGRX 32-bpp framebuffer metadata:
  - `FBIOGET_VSCREENINFO` (`0x4600`, 160-byte buffer): `xres@0`, `yres@4`,
    `bpp@24`, `red.offset@32`, `green.offset@44`, `blue.offset@56`,
    `transp.offset@68`.
  - `FBIOGET_FSCREENINFO` (`0x4602`, 80-byte buffer): id `LexellFB@0`,
    physical `smem_start@16`, `smem_len@24`, `type@28`, `visual@36`,
    `line_length@48`.
- `mmap` requires `CAP_HW_VFIO` and maps the framebuffer into Ring 3 with a
  write-combining 2 MiB hugepage mapping. On first successful `mmap` the kernel
  sets `CoreFb.consoleOwned = 1` and stops mirroring kernel console text into
  the framebuffer, so the desktop owns the pixels.
- The rasterizer (`lexui/host/fb_raster.lxl`) bins 64-byte SDF quads into
  32×32 tiles, hashes each tile's intersecting draw list, and skips unchanged
  tiles with zero math and zero framebuffer writes. The host raster test shows
  roughly 10 ms cold at 1920×1080, `0` dirty tiles for an identical repeat, and
  `1` dirty tile for a cursor-sized edit.
- `lexui/host/plat_lexkernel/vk_backend.lxl` writes only dirty tiles into the
  mapped framebuffer; there is no GPU acceleration or vsync in this path.

### Ring-3 PS/2 (`/dev/ps2raw`) & USB HID (`/run/lexinput.sock`) input

- Ring 0 keeps only a tiny 122-LOC raw PS/2 byte stream in `kernel/ps2.lxl`
  (`/dev/ps2raw`, compiled out cleanly under `--profile server` via
  `desktop_mod.lxl`). PS/2 IRQ1 (keyboard) and IRQ12 (mouse) deliver raw bytes
  into `/dev/ps2raw`, and all scancode/packet state-machine decoding lives in
  Ring 3 inside `lexui/host/plat_lexkernel/ps2_decode.lxl`.
- `lexui/host/plat_lexkernel/platform.lxl` reads both `/dev/ps2raw` (through
  `ps2_decode.lxl`) and the Ring-3 Unix socket `/run/lexinput.sock` (used by
  `xhci_drv --desktop-input` for USB HID keyboards and mice), converting evdev
  codes and modifier bits to LexUI key/pointer/IME-commit events.

### USB desktop input

On desktop USB images the initrd contains `/etc/desktop_input`. `lexinit`
starts `xhci_drv --require-boot-id --desktop-input` before mounting the USB
root. The driver streams key transitions and mouse events directly to Ring-3
`/run/lexinput.sock` instead of duplicating keystrokes on the console. Without
`--desktop-input` the driver retains keyboard-to-TTY behavior.

Connect one USB HID boot keyboard and a separate USB HID boot mouse before
booting. They can share a controller with the boot stick. The driver handles
relative motion, three buttons and an optional fourth wheel byte. xHCI
controllers without MSI-X use event-ring polling so Intel PCH controllers
remain usable. The visible
pointer is drawn on the focused framebuffer. Bluetooth, hot-plug discovery,
report-only HID devices and simultaneous keyboard and mouse interfaces on a
single composite device are not covered by this path.

From `lexell/kernel-poc`, run `python3 tests/test_kvm_lexdesk_usb_input.py
/path/to/desktop.img` to verify workspace switching and pointer movement from
framebuffer pixels with PS/2 disabled. The test uses a snapshot of the image.

### Diagnostic desktop boot

`build_lexos_image.sh --diag-pause` adds `/etc/diag_pause` to the initrd and
three Limine desktop entries: the requested resolution, the firmware-native
video mode and 1024x768. After `lexinit` launches non-desktop services and prints its
diagnostics, it pauses before spawning `lexui-host`. When the boot is clean
(USB xHCI driver reported no warnings/failures via `/tmp/xhci_diag` and lexinit
has no config error), it launches LexDesk immediately without waiting. If
warnings/errors were reported, it waits indefinitely for a key so the log remains
visible for inspection. Normal builds omit this option and launch directly.

## LexDesk (`lexui-host --desk`)

Starting `lexui-host --desk` (launched by `lexlogin` in desktop mode after
acquiring `O_CLOEXEC` display/input FDs and dropping to the session user's
UID/GID) prints `[lexdesk] LEXDESK_READY`, selects a shell (`/mnt/bin/mini_sh`,
`/mnt/bin/sh`, `/bin/sh`, ...), loads `~/.config/lexdesk/config.toml` + the
active `colors.toml` theme and QOI wallpaper, and opens a PTY-backed terminal
workspace. The 28 px 5-slot LexBar (top or bottom, toggleable with
`Super+Shift+Space`) displays workspace pills `1..9` + active ephemeral
workspaces `E10..E15`, a clickable layout-mode chip (`[DWN|SCR|MST|FLT|MON]`),
the focused title with live `/proc/<pid>/status` WLM QoS (`SYS|SLA|INT|BG`) and
sandbox trust (`SBX|PRIV|UNSBX`) badges, a centered clock with Calendar popup,
1 Hz SDF vector CPU/RAM micro-sparklines, display geometry, session user, and
anchored Telemetry / Display / Network / Power popup cards.

Keybindings (`Super` is either `Super`/`Meta` or `Alt+Shift`):

| Keys | Action |
|---|---|
| `Super+Enter` | Spawn/split terminal (auto-dwindle / Scroll column / Master stack) |
| `Super+Space` / `Super+Alt+Space` | Toggle live-indexed Omni-Palette (`@`/`#`/`>`/`:`) / Fuzzy App Launcher |
| `Super+K` | Toggle searchable Keybindings Cheatsheet |
| `Super+T` / `Super+A` | Launch `lexui_taskman` / `lexui_lxa` over `/run/user/<uid>/lexui.sock` |
| `Super+W` / `Super+Q` | Close the focused LexUI window or terminal tile |
| `Super+Alt+L` | Cycle workspace layout (`Dwindle -> Scroll -> Master -> Floating -> Monocle`) |
| `Super+Alt+J` / `Super+Backslash` | Flip split orientation / Master orientation / Scroll column stacking |
| `Super+H/J/K/L` (or Arrows) | Geometric directional focus (Left/Down/Up/Right; pans Scroll columns) |
| `Super+Shift+H/J/K/L` (or Shift+Arrows) | Geometric window swap (`Super+Shift+Enter` swaps with Master) |
| `Super+-` / `Super+=` | Shrink / grow split ratio, Master ratio, or Scroll column width |
| `Super+F` / `Super+Alt+F` | Toggle monocle (`Super+F`) / true fullscreen hiding LexBar (`Super+Alt+F`) |
| `Super+V` / `Super+O` | Toggle floating (`Super+V`) / float & pin across workspaces (`Super+O`) |
| `Super+G` / `Super+Alt+G` / `Super+Alt+Tab` | Toggle window group / absorb neighbor / cycle group tab |
| `Super+S` / `Super+Alt+S` / `Super+\`` | Toggle Scratchpad / stow to Scratchpad / toggle Quake terminal |
| `Super+1..9` / `Super+Tab` | Switch workspace / cycle occupied workspaces (`Super+Alt+N` new ephemeral WS `10..15`) |
| `Super+Shift+1..9` / `Super+Ctrl+Shift+1..9` | Non-destructively move focused window/pane to workspace `N` (follow / silent) |
| `Super+Comma` / `Super+Period` | Move monitor focus left/right across connected heads |
| `Super+Shift+Comma/Period` / `Super+Alt+Comma/Period` | Swap monitor workspaces / move focused window to neighbor monitor |
| `Super+Ctrl+T` / `Super+Ctrl+Space` | Live Theme Picker (9 palettes) / Cycle theme QOI wallpaper |
| `Super+Shift+Backspace` / `Super+Ctrl+Backspace` | Toggle gaps / Toggle centered single-window mode |
| `Super+Shift+Space` | Toggle LexBar visibility |
| `Print` / `Super+Shift+S` | Save fullscreen / focused-window pure-Lexell PNG screenshot to `~/Pictures/` |
| `Super+N` / `Super+Ctrl+Shift+N` / `Super+Ctrl+D` | Dismiss toast / Dismiss all toasts / Toggle Do Not Disturb (`DND`) |
| `Super+Ctrl+L` / `Super+Ctrl+I` / `Super+Escape` | Authenticated Lock Screen / Toggle Stay-Awake / Session & Power popup |

Per-monitor workspaces default to Workspace `1` on `fb0`, Workspace `2` on
`fb1`, Workspace `3` on `fb2`, Workspace `4` on `fb3`. Each monitor renders its
own 28 px LexBar with its active workspace pill; moving the mouse across a
monitor boundary updates cursor focus and the focused workspace. Key transitions
log `[lexdesk] focus monitor=N workspace=W` and
`[lexdesk] moved workspace=W to monitor=N`; startup logs
`[lexdesk] outputs=N` and `[lexdesk] output=N workspace=W`.

Terminal conveniences retained from LexUI: `Ctrl+Shift+H/J` split, `Ctrl+Shift+N/P`
focus, `Ctrl+Shift+T` new tab, `Ctrl+Shift+Q/W` close, `Ctrl+Tab`/`Ctrl+Shift+Tab`
switch tabs, and `Ctrl+=`/`Ctrl+-`/`Ctrl+0` font size.

Launching an app prints `[lexdesk] launched <name> pid=<pid>` (or an error).
LexUI app clients connect to the host's Unix socket and render through the same
host SDF pipeline; `--socket`/`LEXUI_SOCKET` can point a client at an existing
host.

### DP 1.4 MST LexLink hot-attach

- `kernel/lpar.lxl` defines the `LparHeadDesc` wire record (32 bytes:
  `headIdx,width,height,pitch,hostPhysBase,flags,seq`) and the tiny
  `CoreLocal.lpar` descriptor table; Ring 0 contains **zero GPU/modeset code**.
- `/dev/lexlink0` (new `FD_DEV_LEXLINK` device) exposes the channel:
  - `write(fd, desc, 32)` publishes one descriptor (requires `CAP_HW_VFIO`).
    `flags & 1` (`LEXLINK_FLAG_ALLOC`) is a simulation-only helper that
    allocates/zeroes a 2 MiB order-9 linear scanout block from the kernel PMM
    and fills `hostPhysBase`; production helpers pass the real contiguous
    host-physical BAR/UMA address with `flags=0`.
  - `read(fd, buf, n)` returns one text line per ready descriptor:
    `head=1 width=640 height=400 pitch=2560 phys=0x... seq=...`.
  - `mmap(fd, len, PROT_READ|PROT_WRITE, MAP_SHARED, offset=headIdx*4096)`
    maps `hostPhysBase` write-combined (`PTE_WC`, `PTE_MMIO`) into Ring 3.
- `userspace/modeset_helper.c` (installed static as
  `/usr/bin/modeset_helper`) is the in-micro-VM helper: it enumerates DRM
  connectors/CRTCs on `/dev/dri/card0`, allocates linear `DRM_FORMAT_XRGB8888`
  dumb buffers, commits atomic MST KMS modesets (connector `CRTC_ID`, CRTC
  `MODE_ID`/`ACTIVE`, primary-plane `FB_ID`/`CRTC_ID`/`SRC`/`CRTC`), resolves
  the contiguous host-physical scanout base (pagemap PFN + optional
  `LEXLPAR_HOST_PHYS_BASE` translation), publishes both descriptors to
  `/dev/lexlink0`, then sleeps in `poll()` at 0% CPU waiting for hotplug.
  `modeset_helper --simulate --once` publishes two synthetic heads through the
  kernel `LEXLINK_FLAG_ALLOC` path for host E2E testing.
- LexDesk polls `/dev/lexlink0` every 100 ms. On a new descriptor it adds an
  `OutputHead`, logs `[lexdesk] hot-attach output=N workspace=W`, maps the
  linear buffer WC in `syncOutputs`, and starts compositing dirty tiles into it
  live—without restarting the desktop or dropping open PTYs/terminals,
  Taskman, or LXA.
- `lexinit` optionally spawns the headless LexLPAR appliance (`lexvmm --lpar`
  with a minimal `drm/amdgpu` Linux kernel + static `modeset_helper` initrd,
  `QOS_BATCH_BG`, one shared vCPU, only the Radeon iGPU BDF via LexVFIO/AMD-Vi)
  when `mst_kernel`/`mst_initrd` are configured; see the PID 1 section above.
  AMD-Vi `IVRS IVMD` unity ranges are already parsed into `AcpiInfo.rmrr*` and
  1:1 mapped before `GCMD_TE` by `kernel/iommu.lxl`.

## Verification

```bash
# Live kernel/desktop end-to-end gate (unprivileged uid=1000 session, OVMF/q35/KVM,
# PS/2 input, OCR screendumps, ACPI S5 poweroff, e2fsck -fn partition 2)
python3 lexell/kernel-poc/tests/test_kvm_lexdesk.py

# Multi-window compositor, theme/wallpaper, layout/move, chrome/toasts/PNG & lock/manifest gates
python3 lexell/kernel-poc/tests/test_kvm_lexdesk_windows.py
python3 lexell/kernel-poc/tests/test_kvm_lexdesk_themes.py
python3 lexell/kernel-poc/tests/test_kvm_lexdesk_layouts.py
python3 lexell/kernel-poc/tests/test_kvm_lexdesk_chrome.py
python3 lexell/kernel-poc/tests/test_kvm_lexdesk_milestone_d.py

# Multi-head Phase A + DP MST LexLink hot-attach / runtime mode-change / detach gate
python3 lexell/kernel-poc/tests/test_kvm_lexdesk_multihead.py

# Kernel/LexFS multi-user security + interactive lexlogin/desktop security gates
python3 lexell/kernel-poc/tests/test_kvm_kernel_security.py
python3 lexell/kernel-poc/tests/test_kvm_lexdesk_security.py

# Deterministic DP 1.4 MST appliance initrd + kconfig + lexvmm bridge + QEMU PID-1 boot
python3 lexell/kernel-poc/tests/test_mst_appliance.py

# Kernel build invariants: 0 LOCK, 0 XMM/YMM/ZMM, required symbols, and the
# compiler's post-opt <12 KiB stack-depth check (failure aborts the build)
LEXELLC=/home/chris/Work/lexell/lexell/compiler/out/lxlc \
  bash lexell/kernel-poc/scripts/build_and_run_qemu.sh --link-only

# Struct ABI assertions
LXLC=/home/chris/Work/lexell/lexell/compiler/out/lxlc \
  python3 lexell/kernel-poc/tests/verify_abi.py

# Rasterizer tile-dirty + timing test (LXL_CHECK=1 catches leaks)
LXL_CHECK=1 ./lexui/out/lexdesk_raster_test

# PID 1 host tests + lexpkg gate
python3 lexell/kernel-poc/tests/test_lexdesk_lexinit.py
python3 lexell/cmd/lexpkg_gate.py

# Platform builds
LXLC=/home/chris/Work/lexell/lexell/compiler/out/lxlc \
  bash -c 'for p in plat_linux plat_headless plat_lexkernel; do
    $LXLC -L lexui/host/$p lexui/host/main.lxl -O -o /tmp/lexui-host-$p; done'
```

`test_kvm_lexdesk.py` requires `qemu-system-x86_64` with KVM, OVMF (`/usr/share/OVMF/x64` or
`/usr/share/edk2/x64`), `musl-gcc`, `mke2fs`, `e2fsck`, `sfdisk`, and Limine
`BOOTX64.EFI`. If `tesseract` (and ImageMagick) are installed it OCRs
`screendump` PPMs to assert `LEXDESK`/workspace bar, `echo HELLO` output,
interactive `lxlc hello.lxl -o hello` → `./hello` (`hello_lexell` /
`fib(20)=6765`), and the Taskman UI; without OCR it falls back to framebuffer
pixel-difference and color-signature checks.

## Security architecture and remaining notes

- **Multi-user sessions, kernel DAC & display IPC auth (implemented):**
  - `lexlogin` (`/usr/bin/lexlogin`, static musl) authenticates users against
    salted PBKDF2-HMAC-SHA256 `/etc/shadow` (`0600`, `0:0`; `root` locked by
    default; supports `--require-login` or `--autologin <user>`), creates
    `/run/user/<uid>` (`0700`, `O_NOFOLLOW`) and a 32-byte CSPRNG `lexui.token`
    (`0600`), and launches `lexui-host --desk --session-uid <uid> --session-gid <gid>`.
  - The kernel and `lexfsd` enforce UID/GID/SUID/SGID, full VFS/ext4 DAC +
    sticky bits + `chown`, `/dev/{ps2raw,fb*,lexlink0,vda,vdb,nvme0n1,pts/*}`
    access control, `PR_SET_NO_NEW_PRIVS`, `SYS_LEXELL_SET_SANDBOX (480)`,
    seccomp-bpf, and real Unix socket `SO_PEERCRED` + path/mode checks.
  - `lexui-host` acquires `O_CLOEXEC` display/input FDs (`/dev/ps2raw`, `/dev/fb*`,
    `/dev/lexlink0`) and binds root-only `/run/lexinput.sock` (`0600`) for
    Ring-3 `xhci_drv` USB HID before dropping to the session UID/GID with zero
    capabilities and `SANDBOX_APP_PROFILE`, then binds `/run/user/<uid>/lexui.sock`
    (`0600`) and enforces both kernel `SO_PEERCRED` and constant-time
    `OP_AUTH_HELLO` token verification.
- **Multi-window compositor & independent multi-head (implemented):**
  Each LexUI client receives an isolated `NodeArena` and renders inside a
  managed `DeskWindow` (tiled alongside PTY terminals below the 28 px LexBar,
  or floating via `Super+V` with titlebar/button decorations, drag-move,
  edge-resize, z-order scissor clipping, and `Super+F` monocle). Each monitor
  head lays out its own independent tile tree and supports runtime CRTC mode
  changes and detach via `/dev/lexlink0` (`LEXLINK_FLAG_DETACH`) and
  `FBIOPUT_VSCREENINFO`.
- **Static core toolchain & zero-`.so` initrd (implemented):**
  All 27 core boot, OS, shell (`busybox`), compiler (`lxlc`), desktop
  (`lexlogin`, `lexui-host`, `lexui_taskman`, `lexui_htop`, `sqlstudio`,
  `lexui-ctl`), driver, and CLI binaries are verified static ELFs
  (`0 PT_INTERP`), `libz.so.1` is eliminated via pure-Lexell `zlib.lxl`, and
  `initrd.tar` contains zero `.so` or `ld-linux*` files (~280 KiB). Five
  optional partition-2 apps linking external C libraries (`lexdb`, `lexplex`,
  `sqlsh` -> `libzstd.so.1`; `lxa`, `lexui_lxa` -> `libzstd.so.1` +
  `libsqlite3.so.0`) copy their minimal `.so` closure into `/usr/lib` on
  `LexOSRoot` when host static archives are absent.
- **Themes, layouts, chrome, lock screen & manifests (implemented):**
  Unified `colors.toml` / `config.toml` theming (9 WCAG AAA palettes + pre-scaled
  QOI wallpapers), per-workspace layout modes (Dwindle, Scrolling, Master-Stack,
  Floating, Monocle, Window Groups, Quake, Scratchpad, ephemeral `10..15`,
  cross-workspace/monitor moves), live `/proc/<pid>/status` WLM QoS + Sandbox
  trust badges, 5-slot LexBar with 1 Hz SDF micro-sparklines and popups,
  live-indexed Omni-Palette (`Super+Space`), localized OSD/Toasts (`OP_NOTIFY` +
  `lexui-ctl notify`), pure-Lexell PNG/QOI screenshots, declarative workspace
  manifests (`~/.config/lexdesk/layouts/*.toml`), bounded 30 Hz overlay
  micro-motion, and privilege-separated screen lock via `lexlogin`'s private
  `socketpair` auth broker (`--auth-fd 3`, `FD_CLOEXEC`).
- **In-repo DP 1.4 MST appliance builder (implemented):**
  `configs/mst_amdgpu.config` + `scripts/build_mst_appliance.sh` produce a
  deterministic static PID-1 `modeset_helper` initramfs (`mst-initrd.cpio.gz`)
  and minimal `drm/amdgpu` kernel (`mst-vmlinuz`), bundled into LexOS via
  `build_lexos_image.sh --with-mst-appliance` / `--mst-kernel` / `--mst-initrd`
  and bridged over COM2 by `lexvmm --lpar`. Building `mst-vmlinuz` from Linux
  source requires standard kbuild tools (including `bc`).
- **Package trust (open):** `lexpkg` verifies content hashes against the bundle
  manifest (`sha256`/`sha384`) but does not yet enforce signed bundles, a trust
  root, or repository authentication.
- **Missing configured services:** if `/etc/lexos.yaml` lists a service whose
  binary was skipped by the image builder (e.g. `lexplex` on a minimal image),
  `lexinit` keeps retrying it with backoff and logs
  `service <name> missing ...`; build or install the binary to silence it.
