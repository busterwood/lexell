# LexOS & LexDesk: Native Desktop on LexellKernel

LexOS is a bootable UEFI/GPT image built from LexellKernel, a pure-Lexell PID 1
(`lexinit`), and the native `LexUI` desktop (`lexui-host --desk`, "LexDesk").
The desktop path has **no SDL, Vulkan, X11 or Wayland dependency**: it reads
`/dev/input0`, writes `/dev/fb0` through a write-combining mapping, and renders
with the pure-Lexell tile-hash SDF rasterizer.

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
the generated `initrd.tar` with cmdline `initrd` (mod2, dynamic-loader closure
of `lexinit` and installed apps). The builder compiles the kernel with
`build_and_run_qemu.sh --link-only --emit-obj` (zero `gcc`), `lexinit.lxl` with
`lxlc --native` (fallback `lexinit.c` via `musl-gcc`), and `lexfsd`, drivers,
`mini_sh`, and `lexpoweroff` as static musl binaries.

### Build and validate

```bash
export LEXELLC=/home/chris/Work/lexell/lexell/compiler/out/lxlc
export LXL_LIB=/home/chris/Work/lexell-lexdesk/lexell/lib

bash lexell/kernel-poc/scripts/build_lexos_image.sh \
  --size 512M --mode desktop --resolution 1280x800x32 \
  --out /tmp/lexos.img

bash lexell/kernel-poc/scripts/build_lexos_image.sh --check --out /tmp/lexos.img
```

Useful options and overrides (see `--help`): `--kernel-elf`, `--lexfsd-elf`,
`--lexinit-elf`, `--initrd` (extra tar entries), `--rootfs-dir` (overlay),
`--lexcfg-conffile`, `LEXOS_ARTIFACT_DIRS`, `SKIP_DEPS=1`, `MUSL_GCC`,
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

- Services can match PCI devices (`pci_class`, `pci_vendor_device`), be gated by
  `enabled_in`, and are respawned with backoff unless `respawn: false`.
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

### `/dev/fb0`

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

### `/dev/input0`

- `kernel/input.lxl` exposes a 256-entry ring of 16-byte `LexInputEvent`
  records (`kind`, `mods`, `code: u16`, `xOrCp: i32`, `yOrWheel: i32`, `msec:
  u32`) in Core 0's `CoreLocal`. PS/2 IRQ1 (keyboard) and IRQ12 (mouse) are
  routed through the IOAPIC; `/dev/input0` supports `read`, `write`, `epoll`,
  and a read-only `MAP_SHARED` 8 KiB `mmap` of the ring.
- Event kinds: `1` key down, `2` key up, `3` mouse relative motion, `4` mouse
  absolute, `5` mouse buttons, `6` wheel. `code` is a Linux evdev key code for
  keys or the button bitmask (1 left, 2 right, 4 middle) for kind 5. `mods`
  bits: `1` shift, `2` ctrl, `4` alt, `8` super.
- Ring-3 injection: `write(/dev/input0)` or `SYS_LEXELL_INPUT_PUSH (479)`
  accepts batches of 16-byte events (multiple of 16, ≤ 4096 bytes, kind 1..6).
  Both write access and the push syscall require `CAP_HW_VFIO` and `euid == 0`.
- `plat_lexkernel/platform.lxl` converts evdev codes and modifier bits to the
  SDL-compatible modifier mask used by LexUI (shift `0x1`, ctrl `0x40`, alt
  `0x100`, super `0x400`) and emits key/pointer/IME-commit events; printable
  shifted characters are committed as text.

## LexDesk (`lexui-host --desk`)

Starting `lexui-host --desk` (as `lexinit` does in desktop mode) prints
`[lexdesk] LEXDESK_READY`, selects a shell (`/mnt/bin/mini_sh`, `/mnt/bin/sh`,
`/bin/sh`, ...), and opens a PTY-backed terminal workspace. The 28 px top bar
(LexBar) shows workspace pills `1..9`, the focused title, an `SLA` QoS badge,
`LEXDESK CPU -- RAM -- 10.0.2.15`, and a clock.

Keybindings (Super is either `Super`/`Meta` or `Alt+Shift`):

| Keys | Action |
|---|---|
| `Super+Enter` | Split the active terminal tile (vertical divider) |
| `Super+Space` | Toggle launcher palette (`Enter` new terminal, `T` Taskman, `A` LXA, `S` SQL Studio, `H` Htop, `Esc` close) |
| `Super+T` | Launch `lexui_taskman` via the Unix socket (`/run/lexui.sock`) |
| `Super+A` | Launch `lexui_lxa` |
| `Super+Q` | Close the focused tile (if the last tile closes, a fresh terminal spawns) |
| `Super+H/L/K/J` | Focus previous/next tile (also arrow keys) |
| `Super+1..9` | Switch workspace/tab, spawning a terminal if that workspace is empty |
| `Super+F` / `Super+V` | Reserved monocle/floating toggles (no-op currently) |

Terminal conveniences retained from LexUI: `Ctrl+Shift+H/J` split, `Ctrl+Shift+N/P`
focus, `Ctrl+Shift+T` new tab, `Ctrl+Shift+Q/W` close, `Ctrl+Tab`/`Ctrl+Shift+Tab`
switch tabs, and `Ctrl+=`/`Ctrl+-`/`Ctrl+0` font size.

Launching an app prints `[lexdesk] launched <name> pid=<pid>` (or an error).
LexUI app clients connect to the host's Unix socket and render through the same
host SDF pipeline; `--socket`/`LEXUI_SOCKET` can point a client at an existing
host.

## Verification

```bash
# Live kernel/desktop end-to-end gate (builds the image, boots OVMF/q35/KVM,
# drives PS/2 input, OCRs screendumps, powers off, e2fsck -fn partition 2)
python3 lexell/kernel-poc/tests/test_kvm_lexdesk.py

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

## Security notes and current limitations

- **Single-user kiosk session:** `lexinit`, `lexdesk`, terminals and apps run
  under the same root session with no login manager, account separation,
  seccomp/namespace sandbox, or display-server authentication. Any process able
  to connect to `/run/lexui.sock` can drive the desktop IPC; `/dev/fb0` mmap and
  input injection require `CAP_HW_VFIO` + root, but read-only `/dev/input0` and
  the framebuffer are shared by the session. Run only trusted applications.
- **Package trust:** `lexpkg` verifies content hashes against the bundle
  manifest (`sha256`/`sha384`) but does not enforce signed bundles, a trust
  root, or repository authentication; `--root`/`--bindir` are caller-controlled.
  Only install bundles from trusted sources.
- **App clients are full-screen workspaces:** LexUI apps such as Taskman open
  as a full-screen workspace over the LexBar (rendered through the host SDF
  pipeline) instead of floating, decorated windows; there is no window
  manager or multi-window compositor yet.
- **Static poweroff path & initrd:** `/bin/lexpoweroff` is static musl to keep
  shutdown independent of the dynamic loader, while `lexinit.elf` and many
  /usr/bin apps depend on the `ldd` closure captured into `initrd.tar` (and
  dynamic libraries copied into the rootfs). Rebuilding on a host with a
  different glibc/loader can make dynamic apps fail; static `mini_sh` is
  included as a shell fallback.
- **Framebuffer resolution:** the Limine entry resolution (default
  1920x1080x32, tested at 1280x800x32) fixes the desktop size; the software
  rasterizer scales from a single `/dev/fb0` surface and does not support
  runtime mode changes or GPU acceleration.
- **Missing configured services:** if `/etc/lexos.yaml` lists a service whose
  binary was skipped by the image builder (e.g. `lexplex` on a minimal image),
  `lexinit` keeps retrying it with backoff and logs
  `service <name> missing ...`; build or install the binary to silence it.
