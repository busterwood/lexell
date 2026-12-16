#!/usr/bin/env python3
"""Automated verification gate for reproducible in-repo DP 1.4 MST appliance
artifacts, PID-1 modeset_helper, lexvmm --lpar COM2 LexLink bridge, and
build_lexos_image.sh + lexinit --test integration.
"""

from __future__ import annotations

import glob
import gzip
import hashlib
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent

BUILD_MST = KERNEL_POC / "scripts" / "build_mst_appliance.sh"
BUILD_IMG = KERNEL_POC / "scripts" / "build_lexos_image.sh"
MST_CONFIG = KERNEL_POC / "configs" / "mst_amdgpu.config"
LEXVMM_SRC = KERNEL_POC / "userspace" / "lexvmm.c"
MODESET_SRC = KERNEL_POC / "userspace" / "modeset_helper.c"
MUSL_GCC = os.environ.get("MUSL_GCC", "musl-gcc")
QEMU = os.environ.get("QEMU", "qemu-system-x86_64")


def check(cond: bool, msg: str) -> None:
    if not cond:
        raise AssertionError(msg)


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def parse_cpio_newc(raw: bytes) -> dict[str, tuple[int, bytes]]:
    pos = 0
    entries: dict[str, tuple[int, bytes]] = {}
    while pos + 110 <= len(raw):
        magic = raw[pos:pos + 6]
        check(magic == b"070701", f"unexpected cpio magic {magic!r} at offset {pos}")
        mode = int(raw[pos + 14:pos + 22], 16)
        filesize = int(raw[pos + 54:pos + 62], 16)
        namesize = int(raw[pos + 94:pos + 102], 16)
        nstart = pos + 110
        nend = nstart + namesize
        name = raw[nstart:nend].rstrip(b"\x00").decode("utf-8")
        dstart = (nend + 3) & ~3
        dend = dstart + filesize
        if name == "TRAILER!!!":
            return entries
        entries[name] = (mode, raw[dstart:dend])
        pos = (dend + 3) & ~3
    raise AssertionError("cpio archive missing TRAILER!!!")


def assert_static_x86_64_elf(data: bytes, label: str) -> None:
    check(len(data) >= 64 and data[:4] == b"\x7fELF" and data[4] == 2,
          f"{label}: not an ELF64 executable")
    e_machine, = struct.unpack_from("<H", data, 18)
    check(e_machine == 62, f"{label}: e_machine={e_machine}, expected 62 (x86_64)")
    phoff, = struct.unpack_from("<Q", data, 32)
    phentsize, phnum = struct.unpack_from("<HH", data, 54)
    for i in range(phnum):
        ptype, = struct.unpack_from("<I", data, phoff + i * phentsize)
        check(ptype != 3, f"{label}: has PT_INTERP (must be statically linked)")


def find_readable_vmlinuz() -> Path | None:
    env_k = os.environ.get("MST_VMLINUZ")
    if env_k:
        p = Path(env_k)
        if p.is_file() and os.access(p, os.R_OK):
            return p
    patterns = [
        "/boot/vmlinuz-linux*",
        "/boot/vmlinuz*",
        "/usr/lib/modules/*/vmlinuz",
    ]
    cands: list[Path] = []
    for pat in patterns:
        for m in sorted(glob.glob(pat), reverse=True):
            p = Path(m)
            if p.is_file() and os.access(p, os.R_OK):
                cands.append(p)
    return cands[0] if cands else None


def make_synthetic_bzimage(path: Path) -> None:
    buf = bytearray(4096)
    buf[0x1f1] = 4  # setup_sects = 4 -> setup_bytes = 2560
    buf[0x1fe] = 0x55
    buf[0x1ff] = 0xaa
    buf[0x201] = 0x66
    buf[0x202:0x206] = b"HdrS"
    struct.pack_into("<H", buf, 0x206, 0x020f)
    buf[0x211] = 0x01
    struct.pack_into("<I", buf, 0x22c, 0x7fffffff)
    struct.pack_into("<I", buf, 0x230, 0x200000)
    struct.pack_into("<H", buf, 0x236, 0x0001)
    buf[2560:] = b"\x90" * (len(buf) - 2560)
    path.write_bytes(bytes(buf))


def test_deterministic_initrd(td: Path) -> Path:
    print("[1/5] Deterministic MST initramfs + firmware staging + serial framing...")
    out1 = td / "mst1"
    out2 = td / "mst2"
    for out in (out1, out2):
        r = subprocess.run(
            ["bash", str(BUILD_MST), "--initrd-only", "--no-firmware", "--out-dir", str(out)],
            capture_output=True, text=True, timeout=60, check=False,
        )
        check(r.returncode == 0, f"build_mst_appliance failed:\n{r.stdout}\n{r.stderr}")

    initrd1 = out1 / "mst-initrd.cpio.gz"
    initrd2 = out2 / "mst-initrd.cpio.gz"
    h1 = sha256_file(initrd1)
    h2 = sha256_file(initrd2)
    check(h1 == h2, f"non-deterministic mst-initrd.cpio.gz: {h1} != {h2}")
    check((out1 / "manifest.sha256").read_text() == (out2 / "manifest.sha256").read_text(),
          "manifest.sha256 differs between builds")

    entries = parse_cpio_newc(gzip.decompress(initrd1.read_bytes()))
    for req in ("dev", "proc", "sys", "init"):
        check(req in entries, f"initrd missing required entry {req!r}")
    init_mode, init_bytes = entries["init"]
    check((init_mode & 0o111) != 0, f"/init not executable: {oct(init_mode)}")
    assert_static_x86_64_elf(init_bytes, "mst-initrd:/init")

    r_chk = subprocess.run(
        ["bash", str(BUILD_MST), "--check", "--out-dir", str(out1)],
        capture_output=True, text=True, timeout=30, check=False,
    )
    check(r_chk.returncode == 0, f"--check failed:\n{r_chk.stdout}\n{r_chk.stderr}")

    # Test --firmware-dir with a synthetic Radeon 780M firmware blob.
    fw_src = td / "fake_fw"
    fw_src.mkdir()
    blob_data = b"SYNTHETIC_DCN_3_1_4_FIRMWARE_BLOB"
    (fw_src / "dcn_3_1_4_dmcub.bin.zst").write_bytes(blob_data)
    out_fw = td / "mst_fw"
    r_fw = subprocess.run(
        ["bash", str(BUILD_MST), "--initrd-only", "--firmware-dir", str(fw_src), "--out-dir", str(out_fw)],
        capture_output=True, text=True, timeout=60, check=False,
    )
    check(r_fw.returncode == 0, f"firmware build failed:\n{r_fw.stdout}\n{r_fw.stderr}")
    fw_entries = parse_cpio_newc(gzip.decompress((out_fw / "mst-initrd.cpio.gz").read_bytes()))
    fw_key = "lib/firmware/amdgpu/dcn_3_1_4_dmcub.bin.zst"
    check(fw_key in fw_entries, f"firmware blob missing from initrd: {sorted(fw_entries)}")
    check(fw_entries[fw_key][1] == blob_data, "firmware blob content mismatch")

    # Verify modeset_helper serial transport framing (--simulate --once --transport serial).
    mh_bin = td / "modeset_helper_bin"
    mh_bin.write_bytes(init_bytes)
    mh_bin.chmod(0o755)
    serial_out = td / "com2_out.txt"
    serial_out.write_bytes(b"")
    r_ser = subprocess.run(
        [str(mh_bin), "--simulate", "--once", "--transport", "serial", "--lexlink", str(serial_out)],
        capture_output=True, text=True, timeout=15, check=False,
    )
    check(r_ser.returncode == 0, f"modeset_helper serial simulate failed:\n{r_ser.stdout}\n{r_ser.stderr}")
    ser_lines = serial_out.read_text().splitlines()
    check(len(ser_lines) == 2, f"expected 2 serial LEXLINK_DESC lines, got {ser_lines}")
    check(ser_lines[0] == "LEXLINK_DESC head=1 width=640 height=400 pitch=2560 phys=0x0 flags=1", ser_lines[0])
    check(ser_lines[1] == "LEXLINK_DESC head=2 width=480 height=320 pitch=1920 phys=0x0 flags=1", ser_lines[1])

    print(f"  OK sha256={h1[:16]}... ({initrd1.stat().st_size}B, static /init={len(init_bytes)}B, firmware+serial verified)")
    return initrd1


def test_kconfig_fragment() -> None:
    print("[2/5] Validating configs/mst_amdgpu.config kconfig fragment...")
    check(MST_CONFIG.is_file(), f"missing {MST_CONFIG}")
    symbols: dict[str, str] = {}
    for lineno, raw in enumerate(MST_CONFIG.read_text().splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        m = re.match(r"^(CONFIG_[A-Z0-9_]+)=(.+)$", line)
        check(m is not None, f"{MST_CONFIG}:{lineno}: invalid kconfig line: {line!r}")
        sym, val = m.group(1), m.group(2)
        check(sym not in symbols or symbols[sym] == val,
              f"{MST_CONFIG}:{lineno}: contradictory duplicate {sym}: {symbols.get(sym)} vs {val}")
        symbols[sym] = val

    required = {
        "CONFIG_64BIT": "y",
        "CONFIG_SMP": "n",
        "CONFIG_HYPERVISOR_GUEST": "y",
        "CONFIG_PARAVIRT": "y",
        "CONFIG_BLK_DEV_INITRD": "y",
        "CONFIG_RD_GZIP": "y",
        "CONFIG_BINFMT_ELF": "y",
        "CONFIG_DEVTMPFS": "y",
        "CONFIG_DEVTMPFS_MOUNT": "y",
        "CONFIG_PROC_FS": "y",
        "CONFIG_PROC_PAGE_MONITOR": "y",
        "CONFIG_SYSFS": "y",
        "CONFIG_TMPFS": "y",
        "CONFIG_PCI": "y",
        "CONFIG_PCI_MSI": "y",
        "CONFIG_PCIEPORTBUS": "y",
        "CONFIG_ACPI": "y",
        "CONFIG_SERIAL_8250": "y",
        "CONFIG_SERIAL_8250_CONSOLE": "y",
        "CONFIG_SERIAL_8250_NR_UARTS": "2",
        "CONFIG_SERIAL_8250_RUNTIME_UARTS": "2",
        "CONFIG_DRM": "y",
        "CONFIG_DRM_KMS_HELPER": "y",
        "CONFIG_DRM_DISPLAY_HELPER": "y",
        "CONFIG_DRM_DISPLAY_DP_HELPER": "y",
        "CONFIG_DRM_DISPLAY_DP_MST_HELPER": "y",
        "CONFIG_DRM_AMDGPU": "y",
        "CONFIG_DRM_AMD_DC": "y",
        "CONFIG_DRM_AMD_DC_FP": "y",
        "CONFIG_FW_LOADER": "y",
        "CONFIG_FW_LOADER_COMPRESS": "y",
        "CONFIG_FW_LOADER_COMPRESS_ZSTD": "y",
        "CONFIG_ZSTD_DECOMPRESS": "y",
        "CONFIG_NET": "n",
        "CONFIG_SOUND": "n",
        "CONFIG_USB_SUPPORT": "n",
        "CONFIG_BLOCK": "n",
        "CONFIG_MODULES": "n",
        "CONFIG_INPUT": "n",
        "CONFIG_FB": "n",
        "CONFIG_VT": "n",
        "CONFIG_DRM_FBDEV_EMULATION": "n",
        "CONFIG_EXT4_FS": "n",
    }
    for sym, expected in required.items():
        actual = symbols.get(sym)
        check(actual == expected, f"{MST_CONFIG}: {sym} expected={expected!r} actual={actual!r}")
    print(f"  OK ({len(symbols)} symbols validated, {len(required)} critical invariants matched)")


def test_lexvmm_bridge(td: Path, initrd_path: Path, host_vmlinuz: Path | None) -> None:
    print("[3/5] Compiling lexvmm.c (-static -Wall -Wextra -Werror) & running COM2 bridge selftest...")
    lexvmm_bin = td / "lexvmm"
    r_cc = subprocess.run(
        [MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
         f"-I{KERNEL_POC / 'userspace'}", str(LEXVMM_SRC), "-o", str(lexvmm_bin)],
        capture_output=True, text=True, timeout=60, check=False,
    )
    check(r_cc.returncode == 0, f"lexvmm compile failed:\n{r_cc.stdout}\n{r_cc.stderr}")
    assert_static_x86_64_elf(lexvmm_bin.read_bytes(), "lexvmm")

    r_st = subprocess.run(
        [str(lexvmm_bin), "--selftest-bridge"],
        capture_output=True, text=True, timeout=15, check=False,
    )
    check(r_st.returncode == 0 and "LEXVMM_BRIDGE_SELFTEST_PASS" in r_st.stdout and
          "init_size=0x300000" in r_st.stdout and "initrd_gpa=0x7ff000" in r_st.stdout,
          f"--selftest-bridge failed:\n{r_st.stdout}\n{r_st.stderr}")

    kpath = host_vmlinuz
    if kpath is None:
        kpath = td / "synthetic_vmlinuz"
        make_synthetic_bzimage(kpath)
    r_dry = subprocess.run(
        [str(lexvmm_bin), "--lpar", "--qos", "batch-bg",
         "--kernel", str(kpath), "--initrd", str(initrd_path),
         "--vfio-bdf", "0000:c1:00.0", "--dry-run"],
        capture_output=True, text=True, timeout=15, check=False,
    )
    check(r_dry.returncode == 0 and "lpar dry-run OK" in r_dry.stdout,
          f"--lpar --dry-run failed:\n{r_dry.stdout}\n{r_dry.stderr}")
    print(f"  OK {r_st.stdout.strip()} | {r_dry.stdout.strip()}")


def test_build_lexos_image_integration(td: Path, initrd_path: Path) -> None:
    print("[4/5] Testing build_lexos_image.sh MST bundling + --check + lexinit --test...")
    dummy_vmlinuz = td / "mst-vmlinuz"
    make_synthetic_bzimage(dummy_vmlinuz)
    img_path = td / "lexos_mst.img"
    kbuild_dir = td / "kbuild"

    env = os.environ.copy()
    env["BUILD_DIR"] = str(kbuild_dir)

    cmd = [
        "bash", str(BUILD_IMG),
        "--size", "256M",
        "--out", str(img_path),
        "--mst-kernel", str(dummy_vmlinuz),
        "--mst-initrd", str(initrd_path),
        "--mst-vfio-bdf", "0000:c1:00.0",
    ]
    r_img = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=240, check=False)
    check(r_img.returncode == 0, f"build_lexos_image.sh failed:\n{r_img.stdout[-3000:]}\n{r_img.stderr[-2000:]}")

    r_chk = subprocess.run(
        ["bash", str(BUILD_IMG), "--out", str(img_path), "--check"],
        env=env, capture_output=True, text=True, timeout=60, check=False,
    )
    check(r_chk.returncode == 0, f"build_lexos_image.sh --check failed:\n{r_chk.stdout}\n{r_chk.stderr}")
    check("initrd.tar check: clean" in r_chk.stdout and "0 .so/ld-linux" in r_chk.stdout, r_chk.stdout)
    check("static ELF check: 27/27 core binaries verified static (0 PT_INTERP)" in r_chk.stdout, r_chk.stdout)
    check("MST LPAR appliance check: clean" in r_chk.stdout, r_chk.stdout)

    # Extract partition 2 and feed its real /etc/lexos.yaml + /usr/lib/lexos/lpar/* into its real lexinit --test!
    dump = subprocess.run(["sfdisk", "-d", str(img_path)], capture_output=True, text=True, check=True).stdout
    m = re.search(r'start=\s*(\d+),\s*size=\s*(\d+),.*name="LexOSRoot"', dump)
    check(m is not None, f"cannot find LexOSRoot partition in sfdisk dump:\n{dump}")
    p2_start, p2_size = int(m.group(1)), int(m.group(2))
    part2 = td / "part2.img"
    subprocess.run(
        ["dd", f"if={img_path}", f"of={part2}", "bs=512",
         f"skip={p2_start}", f"count={p2_size}", "conv=sparse", "status=none"],
        check=True,
    )

    sim_root = td / "sim_root"
    (sim_root / "etc").mkdir(parents=True)
    (sim_root / "usr" / "bin").mkdir(parents=True)
    (sim_root / "usr" / "lib" / "lexos" / "lpar").mkdir(parents=True)

    for img_file, dst_file in (
        ("/etc/lexos.yaml", sim_root / "etc" / "lexos.yaml"),
        ("/usr/bin/lexinit", sim_root / "usr" / "bin" / "lexinit"),
        ("/usr/bin/lexvmm", sim_root / "usr" / "bin" / "lexvmm"),
        ("/usr/lib/lexos/lpar/vmlinuz", sim_root / "usr" / "lib" / "lexos" / "lpar" / "vmlinuz"),
        ("/usr/lib/lexos/lpar/initrd.cpio.gz", sim_root / "usr" / "lib" / "lexos" / "lpar" / "initrd.cpio.gz"),
    ):
        r_d = subprocess.run(["debugfs", "-R", f"dump {img_file} {dst_file}", str(part2)],
                             capture_output=True, text=True, check=False)
        check(r_d.returncode == 0 and dst_file.exists() and dst_file.stat().st_size > 0,
              f"failed to dump {img_file} from part2: {r_d.stderr}")

    lexinit_exe = sim_root / "usr" / "bin" / "lexinit"
    lexinit_exe.chmod(0o755)
    (sim_root / "usr" / "bin" / "lexvmm").chmod(0o755)

    fb0 = td / "fake_fb0"
    fb0.write_bytes(b"")
    nopci = td / "nopci"
    li_env = os.environ.copy()
    for k in list(li_env):
        if k.startswith("LEXINIT_"):
            del li_env[k]
    li_env.update({
        "LXL_CHECK": "1",
        "LEXINIT_ROOT": str(sim_root),
        "LEXINIT_CONFIG": str(sim_root / "etc" / "lexos.yaml"),
        "LEXINIT_FB": str(fb0),
        "LEXINIT_PROC_PCI": str(nopci),
        "LEXINIT_CMDLINE": "console=ttyS0",
    })
    r_li = subprocess.run([str(lexinit_exe), "--test"], env=li_env,
                          capture_output=True, text=True, timeout=15, check=False)
    check(r_li.returncode == 0, f"lexinit --test failed:\n{r_li.stdout}\n{r_li.stderr}")
    check(f"plan lexlpar program={sim_root / 'usr' / 'bin' / 'lexvmm'} args=9 respawn=true qos=batch" in r_li.stdout,
          f"lexinit did not schedule lexlpar BatchBg slot:\n{r_li.stdout}")
    check("[lexinit] mst kernel=/usr/lib/lexos/lpar/vmlinuz initrd=/usr/lib/lexos/lpar/initrd.cpio.gz vfio_bdf=0000:c1:00.0" in r_li.stdout,
          f"lexinit missing expected mst config summary:\n{r_li.stdout}")
    check("[lexinit] test OK" in r_li.stdout, r_li.stdout)
    print("  OK image --check (25/25 static, 0 .so, MST LPAR valid) + lexinit --test scheduled lexlpar BatchBg slot")


def test_qemu_linux_pid1_boot(initrd_path: Path, host_vmlinuz: Path | None) -> bool:
    print("[5/5] Live QEMU Linux PID-1 boot of mst-initrd.cpio.gz...")
    if host_vmlinuz is None:
        print("  SKIP: no readable host Linux vmlinuz found (set MST_VMLINUZ to enable)")
        return False

    cmd = [QEMU]
    if os.access("/dev/kvm", os.R_OK | os.W_OK):
        cmd += ["-enable-kvm", "-cpu", "host"]
    cmd += [
        "-m", "512M",
        "-kernel", str(host_vmlinuz),
        "-initrd", str(initrd_path),
        # Include bare tokens (quiet, ro, lexlpar.once) that Linux forwards into PID 1 argv
        # to verify PID 1 handles kernel-forwarded args without exiting or panicking.
        "-append", "console=ttyS0,115200 quiet ro lexlpar.host_phys_base=0x20000000 lexlpar.wait_ms=200 lexlpar.once",
        "-serial", "stdio",
        "-display", "none",
        "-monitor", "none",
        "-no-reboot",
    ]
    r = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30, check=False)
    out = r.stdout + "\n" + r.stderr
    check(r.returncode == 0, f"QEMU Linux PID-1 boot failed rc={r.returncode}:\n{out[-3000:]}")
    check("[modeset_helper] init_pid1_env pid=1 /dev=0 /proc=0 /sys=0" in out,
          f"missing PID-1 mount confirmation:\n{out[-3000:]}")
    check("[modeset_helper] starting DRM MST probe dev=/dev/dri/card0 wait_ms=200 max_heads=2 host_phys_base=0x20000000" in out,
          f"missing startup/cmdline diagnostic:\n{out[-3000:]}")
    check("[modeset_helper] no DRM device at /dev/dri/card0 after 200ms" in out,
          f"missing clean no-DRM diagnostic:\n{out[-3000:]}")
    check("[modeset_helper] PID 1 once-mode complete (rc=1), powering off" in out,
          f"missing clean PID-1 poweroff marker:\n{out[-3000:]}")
    check("unknown option" not in out,
          f"PID 1 rejected bare kernel cmdline token:\n{out[-3000:]}")
    check("Kernel panic" not in out and "Attempted to kill init" not in out,
          f"Linux kernel panic detected:\n{out[-3000:]}")
    print(f"  OK booted {host_vmlinuz} -> PID 1 /init mounted /dev,/proc,/sys, handled bare cmdline tokens, powered off cleanly")
    return True


def main() -> int:
    host_vmlinuz = find_readable_vmlinuz()
    with tempfile.TemporaryDirectory(prefix="lexell-mst-appliance-test-") as tdn:
        td = Path(tdn)
        initrd_path = test_deterministic_initrd(td)
        test_kconfig_fragment()
        test_lexvmm_bridge(td, initrd_path, host_vmlinuz)
        test_build_lexos_image_integration(td, initrd_path)
        qemu_ran = test_qemu_linux_pid1_boot(initrd_path, host_vmlinuz)
    qemu_status = "QEMU PID-1 boot" if qemu_ran else "QEMU PID-1 boot SKIPPED"
    print(f"PASS MST appliance gate: deterministic initrd + kconfig + lexvmm bridge + LexOS image/lexinit + {qemu_status}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except AssertionError as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
