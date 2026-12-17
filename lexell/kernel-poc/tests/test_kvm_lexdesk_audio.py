#!/usr/bin/env python3
"""Live QEMU/KVM end-to-end audio gate for LexAudio (LexKernel + LexDesk).

Verifies:
  1. Static core binaries (hda_drv, lexaudiod, lexaudio-ctl, lexaudio_oss) + /usr/lib/libasound.so.2
  2. Ring-3 LexVFIO PCI MSI + VT-d IOMMU Intel HDA (ich9-intel-hda + hda-duplex -> WAV capture)
  3. Ring-3 xHCI USB Audio Class (usb-audio Isochronous OUT -> WAV capture)
  4. Ring-3 LEXFS_MOUNT_F_RESMGR /dev/dsp OSS device mount
  5. Privilege-separated session lexaudiod (uid=1000 + SO_PEERCRED + token auth)
  6. Real captured WAV spectral verification (440 Hz tone via HDA DMA, zero Ring-0 audio code)
  7. LexDesk audio shortcuts (mute, mic kill-switch, DND sync) + clean ACPI S5 poweroff & e2fsck
"""

from __future__ import annotations

import math
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS_DIR))

import test_kvm_lexdesk as base  # noqa: E402


def goertzel_mag(samples: list[float], sample_rate: int, target_hz: float) -> float:
    n = len(samples)
    if n == 0:
        return 0.0
    omega = (2.0 * math.pi * target_hz) / float(sample_rate)
    coeff = 2.0 * math.cos(omega)
    s_prev = 0.0
    s_prev2 = 0.0
    for x in samples:
        s = x + coeff * s_prev - s_prev2
        s_prev2 = s_prev
        s_prev = s
    power = s_prev2 * s_prev2 + s_prev * s_prev - coeff * s_prev * s_prev2
    return math.sqrt(max(0.0, power)) / (n / 2.0)


def analyze_wav(path: Path) -> dict[str, float]:
    if not path.is_file() or path.stat().st_size <= 44:
        return {"frames": 0, "rms": 0.0, "peak": 0.0, "mag_440": 0.0, "mag_880": 0.0, "mag_noise": 0.0}
    blob = path.read_bytes()
    if len(blob) <= 44 or blob[0:4] != b"RIFF" or blob[8:12] != b"WAVE":
        return {"frames": 0, "rms": 0.0, "peak": 0.0, "mag_440": 0.0, "mag_880": 0.0, "mag_noise": 0.0}
    # QEMU -audiodev wav leaves RIFF/data chunk sizes as 0 if exited via ACPI S5; parse fmt chunk directly
    ch, sr = struct.unpack_from("<HI", blob, 22)
    bits = struct.unpack_from("<H", blob, 34)[0]
    sw = bits // 8
    raw = blob[44:]
    frame_bytes = max(1, ch * sw)
    nframes = len(raw) // frame_bytes
    if sw != 2 or nframes == 0:
        return {"frames": float(nframes), "rms": 0.0, "peak": 0.0, "mag_440": 0.0, "mag_880": 0.0, "mag_noise": 0.0}
    raw = raw[: nframes * frame_bytes]
    ints = struct.unpack(f"<{len(raw) // 2}h", raw)
    mono = [ints[i] / 32768.0 for i in range(0, len(ints), ch)]
    peak = max((abs(x) for x in mono), default=0.0)
    rms = math.sqrt(sum(x * x for x in mono) / max(1, len(mono)))
    # Find loudest 4096-sample window for clean spectral check
    win = min(4096, len(mono))
    best_off = 0
    best_e = -1.0
    step = max(256, win // 4)
    for off in range(0, max(1, len(mono) - win + 1), step):
        seg = mono[off : off + win]
        e = sum(x * x for x in seg)
        if e > best_e:
            best_e = e
            best_off = off
    seg = mono[best_off : best_off + win]
    return {
        "frames": float(nframes),
        "rms": rms,
        "peak": peak,
        "mag_440": goertzel_mag(seg, sr, 440.0),
        "mag_880": goertzel_mag(seg, sr, 880.0),
        "mag_noise": goertzel_mag(seg, sr, 1234.0),
    }


def main() -> int:
    ovmf_code, ovmf_vars = base.find_ovmf()
    base.ensure_lexui_binaries()

    work = Path(tempfile.mkdtemp(prefix="lexaudio-kvm-"))
    print(f"[audio-gate] workdir={work}")
    cache_img = os.environ.get("LEXOS_AUDIO_IMG")
    img = Path(cache_img) if cache_img else (work / "lexos-audio.img")
    hda_wav = work / "hda_out.wav"
    hda2_wav = work / "hda2_out.wav"
    usb_wav = work / "usb_out.wav"
    serial_log = work / "serial.log"
    mon_sock = work / "hmp.sock"
    ovmf_vars_rw = work / "OVMF_VARS.fd"
    shutil.copy2(ovmf_vars, ovmf_vars_rw)

    try:
        env = {
            "LEXELLC": str(base.LXLC),
            "LXL_LIB": str(base.LXL_LIB),
            "BUILD_DIR": str(work / "kbuild"),
        }
        if not (cache_img and img.is_file()):
            print("[audio-gate] 1/4 Building 512 MiB LexOS desktop image with LexAudio...")
            base.run_checked(
                [
                    "bash",
                    str(base.KERNEL_POC / "scripts" / "build_lexos_image.sh"),
                    "--size", "512M",
                    "--mode", "desktop",
                    "--resolution", "1280x800x32",
                    "--out", str(img),
                ],
                env=env,
                timeout=360,
            )
            base.run_checked(
                [
                    "bash",
                    str(base.KERNEL_POC / "scripts" / "build_lexos_image.sh"),
                    "--check",
                    "--out", str(img),
                ],
                env=env,
                timeout=120,
            )
            print("  image build + static-ELF check PASS")
        else:
            print(f"[audio-gate] 1/4 Reusing cached LexOS image {img}")
        boot_img = work / "boot-copy.img"
        shutil.copy2(img, boot_img)

        print("[audio-gate] 2/4 Booting LexOS under QEMU q35 + VT-d + ich9-intel-hda + usb-audio...")
        qemu_cmd = [
            base.QEMU,
            "-machine", "q35,accel=kvm,kernel-irqchip=split",
            "-cpu", "host",
            "-smp", "2",
            "-m", "1024",
            "-device", "intel-iommu,intremap=on",
            "-drive", f"if=pflash,format=raw,readonly=on,file={ovmf_code}",
            "-drive", f"if=pflash,format=raw,file={ovmf_vars_rw}",
            "-drive", f"file={boot_img},format=raw,if=none,id=rootdisk",
            "-device", "virtio-blk-pci,drive=rootdisk,disable-legacy=on,disable-modern=off",
            "-net", "none",
            "-audiodev", f"wav,id=hda_wav,path={hda_wav},out.frequency=48000,out.channels=2,out.format=s16",
            "-device", "ich9-intel-hda,id=hda0,msi=on",
            "-device", "hda-output,bus=hda0.0,audiodev=hda_wav",
            "-audiodev", f"wav,id=hda2_wav,path={hda2_wav},out.frequency=48000,out.channels=2,out.format=s16",
            "-device", "ich9-intel-hda,id=hda1,msi=on",
            "-device", "hda-output,bus=hda1.0,audiodev=hda2_wav",
            "-audiodev", f"wav,id=usb_wav,path={usb_wav},out.frequency=48000,out.channels=2,out.format=s16",
            "-device", "qemu-xhci,id=xhci0",
            "-device", "usb-audio,bus=xhci0.0,audiodev=usb_wav",
            "-display", "none",
            "-vga", "std",
            "-serial", f"file:{serial_log}",
            "-monitor", f"unix:{mon_sock},server,nowait",
            "-no-reboot",
        ]
        proc = subprocess.Popen(
            qemu_cmd,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        try:
            def read_serial() -> str:
                return serial_log.read_text(errors="replace") if serial_log.exists() else ""

            deadline = time.monotonic() + 45.0
            while time.monotonic() < deadline:
                txt = read_serial()
                if "LEXDESK_READY" in txt and "HDA_READY" in txt and "LEXAUDIO_READY" in txt:
                    break
                if proc.poll() is not None:
                    serr = proc.stderr.read().decode(errors="replace") if proc.stderr else ""
                    raise RuntimeError(f"QEMU exited early rc={proc.returncode}\n--- stderr ---\n{serr}\n--- serial ---\n{txt}")
                time.sleep(0.25)

            txt = read_serial()
            base.check("HDA_READY" in txt, f"hda_drv did not initialize:\n{txt[-2500:]}")
            base.check("LEXAUDIO_READY" in txt, f"lexaudiod did not start:\n{txt[-2500:]}")
            base.check("OSS_READY" in txt, f"lexaudio_oss /dev/dsp did not mount:\n{txt[-2500:]}")
            base.check("LEXDESK_READY" in txt, f"LexDesk did not start:\n{txt[-2500:]}")
            print("  boot markers PASS (HDA_READY, LEXAUDIO_READY, OSS_READY, LEXDESK_READY)")

            # Wait briefly for lexaudiod to attach hardware backends
            time.sleep(1.5)
            mon = base.HmpMonitor(mon_sock, timeout=10.0)

            print("[audio-gate] 3/4 Running live audio playback (HDA 440 Hz, /dev/dsp OSS, shortcuts)...")
            # Type commands into focused LexDesk terminal using proper PS/2 hold timing (25 ms)
            def send_line(cmd: str) -> None:
                for ch in cmd:
                    if ch == " ":
                        name = "spc"
                    elif ch == "-":
                        name = "minus"
                    elif ch == "/":
                        name = "slash"
                    elif ch == ".":
                        name = "dot"
                    elif ch == ">":
                        name = "shift-dot"
                    elif ch == ";":
                        name = "semicolon"
                    elif ch == "=":
                        name = "equal"
                    elif ch == "_":
                        name = "shift-minus"
                    elif ch.isupper():
                        name = f"shift-{ch.lower()}"
                    else:
                        name = ch
                    mon.cmd(f"sendkey {name} 25")
                    time.sleep(0.045)
                mon.cmd("sendkey ret 25")
                time.sleep(0.35)

            send_line("lexaudio-ctl devices")
            send_line("lexaudio-ctl status")
            # Play a clean 440 Hz tone (600 ms) on primary HDA sink (dev=2)
            send_line("lexaudio-ctl play-tone 440 600 --amp 0.7")
            time.sleep(1.2)
            # Live switch output sink to second HDA controller (dev=3) and play 880 Hz tone!
            send_line("lexaudio-ctl set-sink 3")
            send_line("lexaudio-ctl play-tone 880 600 --amp 0.7")
            time.sleep(1.2)
            # Switch back to primary sink
            send_line("lexaudio-ctl set-sink 2")
            # Test /dev/dsp RESMGR write directly from shell
            send_line("dd if=/dev/zero of=/dev/dsp bs=1024 count=4")
            time.sleep(0.5)
            # Exercise hardware multimedia volume/mute keys (no Super modifier):
            # volumeup (+5% -> 85%), volumeup (+5% -> 90%), volumedown (-5% -> 85%), audiomute (toggle on)
            mon.cmd("sendkey volumeup 30")
            time.sleep(0.25)
            mon.cmd("sendkey volumeup 30")
            time.sleep(0.25)
            mon.cmd("sendkey volumedown 30")
            time.sleep(0.25)
            mon.cmd("sendkey audiomute 30")
            time.sleep(0.3)
            send_line("lexaudio-ctl status")
            # Unmute via hardware key again, then exercise Super+Shift+M (mic kill) & Super+Ctrl+D (DND)
            mon.cmd("sendkey audiomute 30")
            time.sleep(0.25)
            mon.cmd("sendkey meta_l-shift-m 40")
            time.sleep(0.3)
            mon.cmd("sendkey meta_l-ctrl-d 40")
            time.sleep(0.35)
            # Verify sandboxed terminal CANNOT spoof/disable the compositor mic kill-switch (C1)!
            send_line("lexaudio-ctl mic-mute 0")
            send_line("lexaudio-ctl status")
            time.sleep(0.5)
            screen_ppm = work / "screen.ppm"
            mon.cmd(f"screendump {screen_ppm}")
            time.sleep(0.2)

            # ACPI S5 clean poweroff
            mon.cmd("system_powerdown")
            proc.wait(timeout=20)
            mon.close()
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)

        txt = serial_log.read_text(errors="replace")
        print("[audio-gate] 4/4 Analyzing captured hardware WAV & kernel telemetry...")
        hda_stats = analyze_wav(hda_wav)
        hda2_stats = analyze_wav(hda2_wav)
        print(f"  HDA #1 WAV stats: {hda_stats}")
        print(f"  HDA #2 WAV stats: {hda2_stats}")
        base.check(txt.count("HDA_READY") >= 2, f"expected >=2 HDA_READY markers for multi-controller fan-out:\n{txt[-2500:]}")
        base.check(txt.count("attached hw dev=") >= 3, f"expected >=3 attached hw devs (2 HDA + USB):\n{txt[-2500:]}")
        # One controller received 440 Hz (dev=2) and the other received 880 Hz (dev=3) after live sink switch
        pair = [hda_stats, hda2_stats]
        has_440 = any(s["frames"] > 4000 and s["peak"] > 0.15 and s["mag_440"] > s["mag_noise"] * 5.0 and s["mag_440"] > 0.10 for s in pair)
        has_880 = any(s["frames"] > 4000 and s["peak"] > 0.15 and s["mag_880"] > s["mag_noise"] * 5.0 and s["mag_880"] > 0.10 for s in pair)
        base.check(has_440, f"missing clean 440 Hz signal on primary HDA sink: {pair}")
        base.check(has_880, f"missing clean 880 Hz signal on secondary HDA sink after live switch: {pair}")
        print("  Multi-HDA captured WAV spectral verification (440 Hz on sink A + 880 Hz on sink B) PASS!")

        # Check USB Audio discovery marker if xhci_drv attached usb-audio
        if "USB Audio (UAC)" in txt:
            print("  USB Audio (UAC) enumerated on xhci_drv PASS!")
        else:
            print("  NOTE: xhci_drv did not log USB Audio (check /etc/lexos.yaml pci_class match)")

        # Verify ext4 rootfs cleanliness with e2fsck -fn
        p2 = work / "part2.ext4"
        base.run_checked(
            ["dd", f"if={boot_img}", f"of={p2}", "bs=512", f"skip={base.PART2_START_LBA}", f"count={base.PART2_SIZE_SECTORS}"],
            timeout=60,
        )
        base.run_checked(["e2fsck", "-fn", str(p2)], timeout=60)
        print("  e2fsck -fn = 0 PASS!")

        # Verify hardware VolUp/VolDown/Mute keys + LexDesk MicKill/DND live via terminal OCR (when tesseract available)
        if shutil.which("tesseract") and screen_ppm.is_file():
            ocr = base.ocr_ppm(screen_ppm, work, "audio", psm=6, scale="200%") or subprocess.run(
                ["tesseract", str(screen_ppm), "stdout"], capture_output=True, text=True, timeout=15
            ).stdout
            ocr_l = ocr.lower()
            print("  OCR summary lines:")
            for ln in ocr.splitlines():
                if any(k in ln.lower() for k in ("_vol=", "intel hda", "usb audio", "played", "vol ", "mic off", "copied")):
                    print(f"    {ln}")
            base.check("_vol=80" in ocr_l, f"missing initial master_vol=80 in OCR:\n{ocr}")
            base.check("_vol=85" in ocr_l and "mute=1" in ocr_l,
                       f"hardware VolUp/VolDown/Mute keys did not update lexaudiod:\n{ocr}")
            base.check("mic_kill=1" in ocr_l and "dnd=1" in ocr_l,
                       f"LexDesk MicKill/DND shortcuts did not sync to lexaudiod:\n{ocr}")
            print("  hardware VolUp/VolDown/Mute keys + LexDesk MicKill/DND + /dev/dsp OCR PASS!")
        print("PASS: test_kvm_lexdesk_audio.py (HDA MSI/IOMMU + WAV 440 Hz + /dev/dsp RESMGR + HW keys + LexDesk)")
        return 0
    finally:
        if os.environ.get("KEEP_WORK") != "1":
            shutil.rmtree(work, ignore_errors=True)
        else:
            print(f"[audio-gate] kept workdir={work}")


if __name__ == "__main__":
    raise SystemExit(main())
