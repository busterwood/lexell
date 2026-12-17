# LexAudio: Kernel & Desktop Sound Architecture for LexOS / LexDesk

**Branch:** `feat/lexaudio`  
**Core Mandate:** Deliver rock-solid, glitch-free desktop and pro-latency audio across **Intel laptops (HDA + Display Audio)**, **AMD desktops/APUs (FCH HDA + Radeon HDMI/DP Audio)**, **USB Audio Class (UAC1/UAC2)**, and **unmodified Linux applications**—while keeping **zero lines of audio/codec/mixer code in Ring 0**.

---

## 1. Executive Summary & Ring-3 Viability Analysis

### Why Linux Sound Struggled
Linux accumulated five overlapping audio layers—OSS (`/dev/dsp`), ALSA (massive Ring-0 HDA quirk/codec tree + cryptic Ring-3 `libasound` plugin/UCM DSL), PulseAudio (desktop mixing daemon with clock-drift/buffer issues), JACK (pro-audio callback graph with poor desktop hotplug), and PipeWire (unified graph, still riding on ALSA Ring-0 quirks, WirePlumber Lua, D-Bus, and `rtkit` `SCHED_FIFO` workarounds).

### Does Keeping Audio in Ring 3 Cause Any Issues on LexKernel?
**No—for audio, LexKernel's Ring-3 architecture is strictly better than putting drivers in Ring 0**, with one important design distinction around Linux device compatibility:

| Concern | Ring-3 Reality on LexKernel |
|---|---|
| **Throughput** | Stereo 48 kHz `f32le` is **384 KB/s** (8-channel 96 kHz is 3.07 MB/s)—less than 1% of the 2.5GbE NIC (`igc_drv`) and USB mass-storage (`xhci_drv`) throughput already running in Ring 3 over `LexVFIO`. |
| **Wakeup jitter & xruns** | LexKernel provides zero-syscall MSI/MSI-X IRQ forwarding (`LXL_CQE_F_IRQ` into `LexRing`), lock-free per-core EEVDF scheduling with `QOS_CRITICAL_SYS` / `QOS_LATENCY_SLA` (`kernel/wlm.lxl`), and automatic IPC weight donation. Audio drivers and `lexaudiod` cannot be starved by `QOS_BATCH_BG` compiles or disk storms, and need zero `rtkit`/`SCHED_FIFO` hacks. |
| **Fault containment** | An HDA codec reset hang, malformed USB descriptor, or mixer bug never panics the host. Ring 0 revokes IOMMU SLPT, issues PCIe FLR, `lexinit` respawns the driver in milliseconds, and `lexaudiod` re-attaches active streams transparently with a 3 ms de-click fade-in. |
| **Tickless idle** | When no streams are playing or capturing, `lexaudiod` halts hardware DMA rings completely and parks on `epoll_wait`—preserving LexKernel's **0 wakeups/sec** idle guarantee. |
| **Linux device compat via `LEXFS_MOUNT_F_RESMGR`** | **Works great for `/dev/dsp` & `/dev/mixer` (OSS):** `LEXFS_MOUNT_F_RESMGR` already supports `open`/`stat`/`read`/`write`/`O_NONBLOCK`, flat `_IO`/`_IOR`/`_IOW`/`_IOWR` `ioctl()`, and `poll`/`epoll_wait` async `wakeTokens` across cores with 64 KiB SHM data slots (~10 µs per write—negligible vs. a 5–10 ms audio quantum).<br>**Why NOT emulate `/dev/snd/pcm*` (ALSA kernel ABI) via RESMGR:** ALSA's kernel ioctls (`SNDRV_PCM_IOCTL_WRITEI_FRAMES`, etc.) embed *nested user-space pointers* inside ioctl structs and expect writable `mmap()` of hardware DMA/status pages. Emulating that ABI in a resource manager adds complexity and fragile kernel plumbing. Instead, a **thin Ring-3 `libasound.so.2` drop-in shim** + **PulseAudio native socket bridge** (`/run/user/<uid>/pulse/native`) lets unmodified dynamic Linux apps (`mpv`, `ffmpeg`, SDL2/3, browsers, OpenAL, Rust `cpal`) talk directly to `lexaudiod` over zero-copy `memfd` rings, while `/dev/dsp` via `LEXFS_MOUNT_F_RESMGR` covers static/legacy POSIX binaries. |

---

## 2. System Topology

```mermaid
flowchart LR
    subgraph Apps["Session Applications (uid=1000)"]
        nat["Native Lexell Apps<br/>(lexaudio.lxl / lexaudio-ctl)"]
        oss["Static / Legacy Linux Apps<br/>(/dev/dsp via RESMGR)"]
        dyn["Dynamic Linux Apps<br/>(libasound.so.2 / Pulse socket)"]
    end

    subgraph Desktop["LexDesk (uid=1000)"]
        desk["lexui-host --desk<br/>LexBar Audio · Popup · OSD · MIC Pill · DND"]
    end

    subgraph Server["Session Audio Server (uid=1000, sandboxed)"]
        aud["lexaudiod<br/>48 kHz f32le mixer · ASRC · soft-limiter<br/>per-app gain · mic policy · tickless suspend"]
    end

    subgraph Drivers["Hardware-Fenced Ring-3 Drivers (LexVFIO / IOMMU)"]
        hda["hda_drv (PCI 0403)<br/>Intel PCH · AMD FCH · Radeon/Intel HDMI"]
        uac["xhci_drv (USB UAC1/UAC2)<br/>Isochronous TRBs · hotplug headsets/DACs"]
        lpar["Optional LexLPAR Bridge<br/>Bluetooth A2DP/HFP · Intel SOF DSP"]
    end

    nat <-->|"memfd SPSC + eventfd<br/>/run/user/<uid>/lexaudio.sock"| aud
    oss <-->|"LEXFS_MOUNT_F_RESMGR<br/>/dev/dsp"| aud
    dyn <-->|"memfd SPSC / pulse-native"| aud
    desk <-->|"control + meters + MIC state"| aud
    aud <-->|"uniform backend memfd+eventfd<br/>/run/lexaudio-hw/*.sock"| hda
    aud <-->|"uniform backend memfd+eventfd"| uac
    aud <-. "optional" .-> lpar
```

---

## 3. Minimal Ring-0 Kernel Delta (~60 LOC)

LexKernel already has all core IPC and isolation primitives:
- `memfd_create` + `F_ADD_SEALS` + `mmap` (`kernel/memfd.lxl`)
- `eventfd` (`kernel/fdops.lxl`)
- `AF_UNIX` with `SO_PEERCRED` + `SCM_RIGHTS` FD passing (`kernel/syscall_net.lxl`)
- `LEXFS_MOUNT_F_RESMGR` 32-slot pipelined SHM device mounts (`kernel/lexfs.lxl`)
- `LexVFIO` VT-d / AMD-Vi IOMMU SLPT fencing, UC BAR0 mapping, FLR, and `LXL_CQE_F_IRQ` (`kernel/vfio.lxl`)
- WLM EEVDF scheduling and IPC weight donation (`kernel/wlm.lxl`)

**Only two small, general-purpose Ring-0 extensions are needed in `LexVFIO`** (zero audio-specific code; `--profile server` remains unchanged):

1. **PCI MSI (`PCI_CAP_ID_MSI = 0x05`) Support in `kernel/vfio.lxl`:**
   - Currently `vfio.lxl` only scans and programs **MSI-X (`0x11`)**.
   - Real Intel PCH HDA, AMD FCH HDA, AMD Radeon HDMI HDA, and QEMU `ich9-intel-hda` expose **PCI MSI (`0x05`)** (single vector, 32-bit or 64-bit address register), not MSI-X.
   - Add `msiCapOff` / `hasMsi` / `msiIs64` / `msiEnabled` to `VfioDevSlot`, expose `hasMsi` in `VfioDeviceInfo` (reusing reserved/padding or cleanly versioned field without breaking existing offsets), and allow `SYS_LEXELL_VFIO_BIND_IRQ` to fall back to PCI MSI when MSI-X is absent:
     - Program MSI Message Address = `0xfee0_0000 | (targetApicId << 12)` (upper 32 bits = `0` when 64-bit capable).
     - Program MSI Message Data = `vfioVectorForSlot(s)` (edge-triggered, fixed delivery).
     - Set MSI Enable bit (`0x0001` in Message Control) and set PCI Command Interrupt Disable (`bit 10`) to suppress legacy INTx.
     - On `releaseSlot` / FLR, clear MSI Enable cleanly.
2. **Expand `MAX_VFIO_DEVS` from `4` to `8`:**
   - A real desktop/laptop easily claims: xHCI (`0`), Ethernet NIC (`1`), GPU/MST (`2`), Intel/AMD Analog HDA (`3`), and AMD/Intel HDMI HDA (`4`) — exceeding 4 slots.
   - `CoreLocal.vfioIrqPending` is *already* an 8-bit `byte` mask (`bits 0..7`)!
   - Keep slots `0..3` on IDT vectors `0x35..0x38` (zero change to existing gates) and map slots `4..7` onto free IDT vectors `0x3b..0x3e` (`0x39..0x3a` remain i8042 PS/2).
   - `CoreLocal` grows by `< 1 KiB`, staying well inside the `64 KiB` limit.

All kernel build invariants remain strictly enforced: `0 LOCK`, `0 XMM/YMM/ZMM`, `< 12 KiB` stack proof, `0` leaked frames, and `verify_abi.py` green.

---

## 4. Hardware Driver Architecture (100% Ring 3)

Every audio hardware driver registers one or more sinks/sources with `lexaudiod` over a simple uniform **Backend Ring Protocol** (`/run/lexaudio-hw/<name>.sock`, `0660` root:`lexaudio` or pre-opened by `lexlogin`):
- Capabilities descriptor: device name, kind (`hda-analog`, `hda-hdmi`, `usb-uac`, `lpar`), direction (`playback` / `capture`), supported sample rates (`48000`, `44100`, `96000`), channel count, native PCM format, jack-plugged state, and hardware volume dB range.
- Data plane: shared `memfd` SPSC ring (`f32le` or driver-native `s16le`/`s32le`) + `eventfd` quantum wakeup + monotonic hardware clock stamp `(frames_transferred, clock_monotonic_ns)`.
- Lifecycle: `START_STREAM`, `STOP_STREAM` (for tickless idle suspend!), `SET_HW_GAIN`, `HOTPLUG_EVENT`.

### 4.1 `hda_drv`: Intel Laptop, AMD FCH & HDMI/DP Audio (PCI Class `0403`)
A single clean Ring-3 driver (`userspace/hda_drv.c`, static musl ELF, ~1,500–2,000 LOC) supports **all** Intel HDA specification 1.0a controllers:
- **Multi-controller discovery:** `lexinit` (or `hda_drv --scan-all`) discovers every PCI class `0403` device from `/proc/pci`:
  - **Intel PCH HDA** (`vendor 0x8086`, e.g., Latitude 5590 / Sunrise Point / Cannon Lake / Tiger Lake) — typically carries both an analog codec (Realtek ALC256/ALC295/ALC3246) at codec address `0` and an Intel Display Audio HDMI/DP codec at codec address `2`.
  - **AMD FCH Azalia HDA** (`vendor 0x1022`) — motherboard analog speakers/headphone/mic.
  - **AMD Radeon HDMI/DP Audio** (`vendor 0x1002`, PCI function `.1` paired with GPU `.0`) — digital HDMI/DP audio pins.
  - **QEMU `ich9-intel-hda` / `intel-hda` + `hda-duplex`** — used directly in our automated KVM CI gate!
- **Controller Initialization & Vendor Quirks:**
  - Claim PCI BDF via `SYS_LEXELL_VFIO_CLAIM`, bind PCI MSI via `SYS_LEXELL_VFIO_BIND_IRQ` into `LexRing` (`LXL_CQE_F_IRQ`).
  - Controller snoop enable (Intel `TCSEL`/`DEVC` snoop; AMD/ATI `0x42`/`0x48` snoop bits where applicable) so DMA buffers stay cache-coherent without manual clflush storms.
  - Reset controller (`GCTL.CRST` 0 → 1), wait for `STATESTS` codec bitmap, set up **CORB** (Command Outbound Ring Buffer, 256 × 4 B) and **RIRB** (Response Inbound Ring Buffer, 256 × 8 B) inside the IOMMU-fenced DMA arena, plus optional **DMA Position Buffer** (`DPLBASE`/`DPUBASE`) with `SDnLPIB` fallback.
- **Codec Graph Discovery (Zero Compiled-In C Quirk Bloat):**
  - Enumerate Audio Function Groups (`AFG`) and widgets (`Audio Output`, `Audio Input`, `Audio Mixer`, `Pin Complex`).
  - Read UEFI's pre-programmed **`Pin Configuration Default` (`0xF1C`)** verb on every Pin Complex:
    - Connectivity (`bits 31:30`): skip `01` (not connected).
    - Default Device (`bits 23:20`): identify `Speaker (1)`, `HP Out (2)`, `Line Out (0)`, `Digital Out / HDMI / DP (4/5)`, `Mic In (10)`.
    - Association & Sequence (`bits 7:0`): group related jacks (e.g., headphone jack auto-muting internal speakers).
  - Walk widget connection lists (`0xF02`) backward from each active output pin to find a free DAC (`Audio Output`) and optional Mixer, unmute all amps along the path (`0x3`), enable **EAPD** (`0x70C` bit 1) on laptop speaker pins, and set Pin Widget Control (`0x707`: Out Enable + HP Amp for headphones).
  - Support an optional declarative TOML override file (`/usr/share/lexaudio/hda-quirks.toml`) keyed by `(pci_subsys_vendor, pci_subsys_device, codec_vendor_id)` for quirky laptops without recompiling.
- **HDMI / DisplayPort Audio Specifics (AMD Radeon `.1` & Intel Display Audio):**
  - For Pin Complexes with `Digital (bit 9)` / `HDMI` / `DP` capability:
    - Enable Digital Converter (`0x70D` DIGEN) and set channel status (`48 kHz`, LPCM 2ch).
    - Read Pin Sense (`0xF09`: Presence Detect + **ELD Valid** bit 30) and parse the **ELD (EDID-Like Data)** buffer (`0xF2F`) to extract monitor name, speaker allocation, and supported LPCM SADs.
    - **UEFI GOP Fallback:** Some UEFI GOP firmwares initialize the HDMI TMDS/DP video link cleanly without writing an ELD block to the audio codec. When Presence Detect is set (or no analog pin exists and a GOP head is active), `hda_drv` still exposes the HDMI sink (labeled `HDMI / DisplayPort Output`) and enables the converter-to-pin path so audio plays immediately under UEFI GOP!
    - **Coexistence with `LexLPAR` DP 1.4 MST Appliance:**
      - When ACS isolates Radeon `.0` (GPU) from `.1` (HDMI HDA)—true on modern AMD Ryzen iGPUs—`modeset_helper` inside `LexLPAR` drives KMS modeset + writes fresh HDMI/DP InfoFrames and ELD on `.0`, while host Ring-3 `hda_drv` drives `.1` natively and reacts to Unsolicited Responses (`0x708`) for live monitor hotplug!
      - If a board's IOMMU groups `.0` and `.1` together so both must enter `LexLPAR`, the LPAR exposes the HDMI sink back to host `lexaudiod` over the `LexLPAR` audio ring bridge (same pattern as `/dev/lexlink0`).
- **Stream DMA Engine (BDL + IOC Interrupts):**
  - Allocate a 4-entry (or 8-entry) **Buffer Descriptor List (BDL)** in the IOMMU DMA arena, each entry sized to one audio period (e.g., 256 frames × 4 bytes = 1,024 B or 512 frames × 4 bytes = 2,048 B at 48 kHz `s16le` stereo, or `s32le` 24/32-bit when supported) with `IOC = 1`.
  - Program stream format (`SDnFMT`: 48 kHz, 16-bit or 32-bit, 2ch), bind stream ID to the target DAC (`0x706`), and run strictly event-driven off `LXL_CQE_F_IRQ` (with a bounded timer fallback if a controller lacks MSI).
  - On `STOP_STREAM` (idle), clear `SDnCTL.RUN` and `IOCE` so the controller generates **0 interrupts/sec**.

### 4.2 USB Audio Class (`UAC1` / `UAC2`) inside Ring-3 `xhci_drv.c`
USB headsets, USB-C DAC dongles, and monitor USB audio hubs speak vendor-neutral USB Audio Class with **zero motherboard pin quirks**:
- **xHCI Isochronous Transfers (0 Ring-0 LOC):**
  - Add `TRB_TYPE_ISOCH (5)` support to `userspace/xhci_drv.c`: configure periodic Isochronous OUT/IN endpoints (`EP Type = 1 / 5`) with `Max ESIT Payload`, `Interval`, `Mult`, and `MaxBurst` from endpoint descriptors; queue Isoch TRBs with `SIA` (Start Isoch ASAP) or explicit Frame ID (`MFINDEX`), `IOC` on period boundaries.
- **UAC1 & UAC2 Descriptor Parsing:**
  - Match USB Interface Class `0x01` (Audio), Subclass `0x01` (AudioControl) + `0x02` (AudioStreaming).
  - Parse AudioControl topology (Input Terminal → Feature Unit for volume/mute → Output Terminal) and AudioStreaming alt-settings (finding `PCM 16-bit/24-bit @ 48 kHz` stereo alt-setting `1+`, switching to alt-setting `0` zero-bandwidth when idle for tickless power saving!).
  - Support UAC2 Clock Source (`SET_CUR` sample frequency) and UAC1 Endpoint `SAMPLING_FREQ_CONTROL`.
  - Support USB Asynchronous OUT feedback endpoints (when present) to feed exact rate ratio to `lexaudiod`'s ASRC.
- **Backend Integration:** `xhci_drv` exposes discovered USB audio devices to `lexaudiod` over the exact same `/run/lexaudio-hw/usb-<slot>.sock` Backend Ring Protocol, and cleanly emits hotplug-disconnect events on port detach.

### 4.3 Optional `LexLPAR` Escape Hatch (Bluetooth & Intel SOF DSP)
Laptops with Intel cAVS/SOF DSP-only speakers or Bluetooth headsets (A2DP/HFP/LE Audio) follow [DRIVER_ARCHITECTURE.md](file:///home/chris/Work/lexell/lexell/kernel-poc/docs/DRIVER_ARCHITECTURE.md#L73-L75): never port BlueZ or SOF into Ring 0; bridge them from the isolated micro-VM over the uniform Backend Ring Protocol.

---

## 5. `lexaudiod`: Privilege-Separated Ring-3 Sound Server

### 5.1 Security & Multi-User Session Model
Matches `lexlogin` → `lexui-host --desk` ([LEXDESK.md](file:///home/chris/Work/lexell/LEXDESK.md#L78-L85)):
- `lexlogin` creates `/run/user/<uid>/lexaudio.token` (32-byte CSPRNG, `0600`), pre-opens the seat's hardware backend sockets (`O_CLOEXEC`), spawns `lexaudiod` dropped to the session `uid`/`gid` with zero capabilities and `PR_SET_NO_NEW_PRIVS`, listening on `/run/user/<uid>/lexaudio.sock` (`0600`).
- Every client connection is authenticated via:
  1. Kernel `SO_PEERCRED` (`uid == session_uid`, recording exact `pid` for mixer display, WLM QoS badge lookup from `/proc/<pid>/status`, and audit).
  2. Constant-time `AUTH_HELLO` verification of `/run/user/<uid>/lexaudio.token` (for native clients; the trusted `/dev/dsp` RESMGR adapter uses the same credential check).
- **Capture Privacy Enforcement:**
  - Playback streams are permitted for authenticated session clients.
  - **Capture streams (`DIR_CAPTURE`, microphone or system loopback)** are **denied by default** for sandboxed (`SBX`) processes unless explicitly granted by user policy or the LexDesk prompt/config; any active capture stream immediately triggers an unspoofable `EVT_CAPTURE_STATE` notification to LexDesk (driving the red `MIC` LexBar pill) and respects the global hardware/server mic kill-switch (`Super+Shift+M`).

### 5.2 Wire Protocol & Zero-Copy `memfd` SPSC Ring
Control messages over `/run/user/<uid>/lexaudio.sock` use a compact 16-byte framed header (`magic="LXAU"`, `version=1`, `op`, `len`, `seq`):
- `OP_HELLO` (token, app name, role: `media|call|notification|game|pro|system`) → `OP_HELLO_OK` (server caps, default sink/source).
- `OP_OPEN_STREAM` (direction, sample_rate, channels, format, quantum_frames, mode: `buffered|callback`, target_device_id) → `OP_STREAM_READY` + **2 FDs via `SCM_RIGHTS`**:
  1. `ring_memfd`: Shared memory ring (`LexAudioRingHdr` at page 0 + interleaved `f32le` or `s16le` circular buffer).
  2. `wake_eventfd`: Signaled by `lexaudiod` each quantum (or when free space ≥ 1 quantum) so clients never busy-spin.
- `OP_START_STREAM`, `OP_PAUSE_STREAM`, `OP_DRAIN_STREAM`, `OP_CLOSE_STREAM`.
- `OP_LIST_DEVICES`, `OP_SET_DEFAULT_SINK`, `OP_SET_DEFAULT_SOURCE`, `OP_SET_VOLUME` (per-device or per-stream, in millibels `i32` or perceptual `u16` `0..10000`), `OP_SET_MUTE`, `OP_MOVE_STREAM`, `OP_SET_DND`, `OP_SUBSCRIBE_EVENTS`.
- Server events: `EVT_DEVICES_CHANGED`, `EVT_STREAMS_CHANGED`, `EVT_VOLUME_CHANGED`, `EVT_METERS` (bounded 20 Hz peak/RMS levels while popup is open; 0 Hz when closed!), `EVT_CAPTURE_STATE` (active mic/loopback PIDs + kill-switch state).

```c
/* Page 0 of ring_memfd (cache-line separated producer/consumer indices) */
struct lexaudio_ring_hdr {
    uint32_t magic;            /* 0x5541584C "LXAU" */
    uint32_t version;          /* 1 */
    uint32_t sample_rate;      /* e.g. 48000 */
    uint16_t channels;         /* 1..8 (default 2) */
    uint16_t format;           /* 1=f32le, 2=s16le, 3=s32le */
    uint32_t capacity_frames;  /* power of two, e.g. 4096 (~85 ms @ 48 kHz) */
    uint32_t quantum_frames;   /* e.g. 256 (5.33 ms @ 48 kHz) */
    uint32_t flags;            /* CALLBACK_MODE, MUTED, XRUN_FLAG */
    uint32_t pad0;
    uint8_t  _pad_cl0[32];

    /* Cache line 1: Producer owned (app for playback, server for capture) */
    uint64_t write_frames;     /* monotonic frame counter */
    uint64_t write_ts_ns;      /* CLOCK_MONOTONIC */
    uint8_t  _pad_cl1[48];

    /* Cache line 2: Consumer owned (server for playback, app for capture) */
    uint64_t read_frames;      /* monotonic frame counter */
    uint64_t hw_clock_ns;      /* hardware DAC timestamp at last quantum */
    uint32_t xrun_count;
    uint32_t state;            /* STOPPED=0, RUNNING=1, PAUSED=2, DRAINING=3 */
    uint8_t  _pad_cl2[40];
};
/* Audio samples begin immediately at byte offset 4096 (page 1) */
```

### 5.3 Mixing, DSP Hygiene & Tickless Suspend
- **Canonical Mix Bus:** `f32le` stereo (extensible to 8ch) at `48,000 Hz` (with optional exclusive rate-follow for single-stream 44.1/96 kHz).
- **Perceptual Volume Curve:** UI percentage `p ∈ [0, 1]` maps to a smooth `-60 dB .. 0 dB` cubic/dB taper (`gain = p^3` or `10^((p-1)*60/20)` with exact `0.0` at `p == 0`), avoiding Linux's harsh linear sliders.
- **De-click Ramps:** Linear 3 ms (144 frames @ 48 kHz) gain ramp on stream start, pause, mute/unmute, underrun silence insertion, and live sink hot-switch.
- **Soft-Clipping Master Limiter:** `tanh`-style soft saturation above `-1 dBFS` (`0.891`) so multiple concurrent loud streams never wrap or harshly clip.
- **Adaptive Resampling (ASRC):** Cubic Hermite / windowed-sinc resampler driven by a lightweight PI delay-locked loop when a client sample rate differs from the sink rate or when a secondary sink drifts relative to the master clock.
- **Do Not Disturb & Role Ducking:** When `DND` is enabled (`Super+Ctrl+D`), `notification` role streams are silently dropped/muted; `call` streams optionally duck `media` by `-12 dB`.
- **Tickless Idle Suspend:** When zero streams are `RUNNING` (or all streams have produced silence for 500 ms), `lexaudiod` sends `STOP_STREAM` to active hardware backends and blocks in `epoll_wait` → **0 timer/IRQ wakeups/sec**.

---

## 6. Linux Application Compatibility Layer (Ring 3 Only)

| Linux App Category | Mechanism | Ring-0 LOC | Where It Lives |
|---|---|---|---|
| **Native Lexell apps & LexDesk** | `lexaudio.lxl` static client SDK + `lexaudio-ctl` CLI | `0` | `lexell/lib/lexaudio.lxl`, `lexell/cmd/lexaudio_ctl.lxl` |
| **Static / POSIX / Legacy Linux binaries** | `/dev/dsp` & `/dev/mixer` via **`LEXFS_MOUNT_F_RESMGR`** (`SNDCTL_DSP_SETFMT`, `CHANNELS`, `SPEED`, `GETOSPACE`, `GETISPACE`, `SYNC`, `RESET`, `read`/`write`/`poll`/`epoll`) | `0` | `userspace/lexaudio_oss.c` (or built-in adapter in `lexaudiod`) |
| **Dynamic Linux apps using ALSA (`mpv`, `ffmpeg`, SDL, browsers, `aplay`)** | Thin Ring-3 **`libasound.so.2`** drop-in implementing core `snd_pcm_*` and `snd_mixer_*` directly over `lexaudiod`'s `memfd` SPSC ring | `0` | `userspace/libasound_lex.c` → `/usr/lib/libasound.so.2` |
| **Dynamic Linux apps using PulseAudio (`libpulse`, Chromium/Firefox/Electron)** | Optional `lexaudio-pulse` wire bridge on `/run/user/<uid>/pulse/native` (Phase 4B) | `0` | `userspace/lexaudio_pulse.c` |

This preserves LexOS's 100% static zero-`.so` initrd while giving partition-2 Linux applications full mixed, hot-swappable, volume-controlled audio with zero Ring-0 ALSA code.

---

## 7. LexDesk UI & Keybindings Integration

Integrates cleanly into the existing 5-slot 28 px **LexBar**, anchored popups, dirty-tile OSD pills, and Omni-Palette ([LEXDESK.md](file:///home/chris/Work/lexell/LEXDESK.md)):

- **LexBar Right Cluster:**
  - Compact Audio chip: `VOL 75%` (or `MUTE`) with click-to-open anchored **Audio Popup Card** and scroll-wheel volume adjust.
  - Unspoofable red **`MIC`** badge whenever any process holds an active capture stream (tooltip/popup shows exact app name + PID + `SBX`/`PRIV` badge), or `MIC OFF` when kill-switched.
- **Anchored Audio Popup Card:**
  - Output device list (live one-click switch between Speakers, Headphones, HDMI/DP, USB DAC).
  - Master output slider + mute button.
  - Input device list + Mic gain slider + global Mic Kill-Switch toggle.
  - **Per-app active streams section:** App name, live WLM QoS (`SLA`/`INT`) & Sandbox (`SBX`/`PRIV`) badges, real-time SDF peak meter bar, per-app volume slider, mute toggle, and sink routing selector.
- **Localized Dirty-Tile OSD Pills & Keybindings:**
  - `XF86AudioRaiseVolume` / `Super+Alt+Equal`: +5% volume + localized OSD pill.
  - `XF86AudioLowerVolume` / `Super+Alt+Minus`: −5% volume + localized OSD pill.
  - `XF86AudioMute` / `Super+Alt+M`: Toggle master mute + OSD pill.
  - `XF86AudioMicMute` / `Super+Shift+M`: Global Mic Kill-Switch + OSD pill.
  - `Super+Ctrl+D` (existing DND toggle): notifies `lexaudiod` to silence `notification`-role audio.
- **Omni-Palette (`Super+Space`):** Indexes `> Audio: Mute / Unmute`, `> Audio: Toggle Mic Kill-Switch`, `> Audio: Switch Output -> <sink>`, and `> Audio: Open Mixer`.

---

## 8. Phased Implementation & Verification Gates

| Phase | Deliverables | Ring-0 LOC | Live Verification Gate |
|---|---|---|---|
| **Phase 1: Kernel MSI + 8-Slot VFIO** | PCI MSI (`0x05`) in `kernel/vfio.lxl`; 8 VFIO slots (`0x35..0x38`, `0x3b..0x3e`) in `trap.S`/`boot.S`/`proc.lxl`/`vfio.lxl` | `~60` LOC | `verify_abi.py`, `build_and_run_qemu.sh --link-only` (`0 LOCK`, `0 XMM`, `< 12 KiB` stack), existing `test_bare_metal.py` + `test_kvm_e2e.py` |
| **Phase 2: `lexaudiod` + SDK + `lexaudio-ctl`** | Privilege-separated Ring-3 `lexaudiod`, `memfd`+`eventfd` SPSC protocol, `f32le` mixer/limiter/de-click/ASRC/tickless-suspend, `lexaudio.lxl`, `lexaudio-ctl` | `0` LOC | Host unit tests + `test_kvm_lexdesk_audio.py` (mixing, dB volume, limiter, DND, mic privacy, tickless idle) |
| **Phase 3: Real Ring-3 Drivers (`hda_drv` + `xhci_drv` UAC)** | `userspace/hda_drv.c` (Intel PCH, AMD FCH, Radeon/Intel HDMI + ELD/GOP fallback, QEMU `ich9-intel-hda`); Isochronous TRBs + UAC1/UAC2 in `userspace/xhci_drv.c` | `0` LOC | Live QEMU/KVM **`test_kvm_lexdesk_audio.py`**: `-device ich9-intel-hda,msi=on -device hda-duplex,audiodev=wav0` AND `-device usb-audio,audiodev=wav1`, capture real `.wav`, verify 440 Hz + 880 Hz mixed spectrum & SNR, zero dropouts under `QOS_BATCH_BG`, and `SIGKILL` `hda_drv` → PCIe FLR → respawn recovery |
| **Phase 4: Linux App Compat (Ring 3)** | `/dev/dsp` + `/dev/mixer` via `LEXFS_MOUNT_F_RESMGR`; thin `libasound.so.2` drop-in shim | `0` LOC | Live KVM test playing raw PCM through `/dev/dsp` (`open`/`ioctl`/`write`/`poll`) and dynamic `libasound.so.2` (`snd_pcm_open`/`snd_pcm_writei`) into captured WAV |
| **Phase 5: LexDesk UI Integration** | LexBar Audio chip + `MIC` indicator, anchored Audio Popup Card, OSD pills, media keys, DND hook, Omni-Palette actions, `build_lexos_image.sh` + `lexinit`/`lexlogin` wiring | `0` LOC | Live KVM LexDesk screenshot/OCR + interaction gate verifying LexBar audio chip, popup, OSD pill, mic indicator, and clean ACPI S5 poweroff (`e2fsck -fn = 0`) |
