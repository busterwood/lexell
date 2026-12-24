#!/usr/bin/env bash
set -euo pipefail

# build_lexos_image.sh -- Build a rootless, UEFI/GPT LexOS desktop/server image.
#
# Layout (GPT, 1 MiB aligned):
#   Partition 1  64 MiB  FAT32 ESP      EFI/BOOT/BOOTX64.EFI (Limine),
#                                       boot/{limine.conf,kernel.elf,lexinit.elf,
#                                             lexfsd.elf,initrd.tar}
#                                       initrd.tar = ldd closure of lexinit + apps
#   Partition 2  rest    ext4 4 KiB     /usr/bin (+ /bin links), /usr/lib/lexell/lib,
#                         journaled   /etc/lexos.yaml, /home/lex, fonts, /var/lexcas
#   Partition 3  16 MiB  FAT32 LEXCFG   editable config files (lexos.conf / lexplex.conf)
#
# Limine entries: LexOS Desktop, LexOS Headless Server, LexOS Recovery Shell.
# The first module is lexinit.elf (mod0); lexfsd.elf carries cmdline "lexfsd"
# so boot.S assigns it mod3; the auto-generated initrd.tar gets cmdline
# "initrd" (mod2) and carries the dynamic-loader closure for mod0 lexinit.
#
# Usage:
#   scripts/build_lexos_image.sh [options]
#
# Options:
#   --size SIZE            total image size, 256M..2G (default 256M; suffix M or G)
#   --mode auto|desktop|server   default auto (desktop if lexui-host is present)
#   --out PATH             output image (default <kernel-poc>/build/lexos.img)
#   --resolution WxHxB     Limine resolution for desktop/server (default 1920x1080x32)
#   --kernel-elf PATH      reuse a built kernel.elf instead of building it
#   --lexfsd-elf PATH      reuse a built lexfsd.elf
#   --lexinit-elf PATH     reuse a built lexinit.elf (default: compile
#                          userspace/lexinit.lxl with lxlc --native when present,
#                          else fall back to userspace/lexinit.c via musl-gcc)
#   --initrd PATH          extra tar entries merged into the generated initrd.tar
#   --rootfs-dir DIR       overlay a rootfs directory onto the generated ext4 tree
#   --lexcfg-conffile PATH content for the LEXCFG FAT partition config files
#   --mst-kernel PATH      bundle LexLPAR MST Linux kernel (/usr/lib/lexos/lpar/vmlinuz)
#   --mst-initrd PATH      bundle LexLPAR MST initramfs (/usr/lib/lexos/lpar/initrd.cpio.gz)
#   --mst-vfio-bdf BDF     pin iGPU PCI BDF in /etc/lexos.yaml (e.g. 0000:c1:00.0)
#   --with-mst-appliance DIR  pick up DIR/mst-vmlinuz and DIR/mst-initrd.cpio.gz
#   --build-mst-initrd     build mst-initrd.cpio.gz via build_mst_appliance.sh --initrd-only
#   --fbsim                add a test-only fbsim module (simulated 2nd GOP head)
#   --diag-pause           pause before LexDesk until a key is pressed; add native-video diagnostic entry
#   --require-login        disable autologin; lexlogin prompts interactively on framebuffer
#   --autologin USER       autologin user for desktop images (default: lex)
#   --user-pass PASS       password hashed into /etc/shadow for user lex (default: lex)
#   --check                validate an existing --out image and exit
#   -h, --help             show this help
#
# Environment overrides:
#   LEXELLC       lxlc binary (default: <repo>/lexell/compiler/out/lxlc, else
#                 the main worktree's compiler/out/lxlc)
#   LXL_LIB       stdlib directory (default: <repo>/lexell/lib)
#   MUSL_GCC      musl-gcc (default: musl-gcc)
#   LIMINE_EFI    Limine BOOTX64.EFI (default: /usr/share/limine/BOOTX64.EFI)
#   BUSYBOX_BIN   BusyBox binary for /usr/bin/busybox (default: compile
#                 lexell/busybox/busybox.lxl with lxlc)
#   KERNEL_ELF / LEXFSD_ELF / LEXINIT_ELF alternative to the matching flags
#   LEXOS_ARTIFACT_DIRS  colon-separated extra directories searched for app binaries
#   SKIP_DEPS=1   do not copy host dynamic-library dependencies into the rootfs
#
# Rootless: builds FAT partitions with make_fat32_esp.py and ext4 with
# mke2fs -d (no loop mounts, no root). Validation uses sfdisk --verify,
# e2fsck -fn on the extracted root partition, fsck.fat -n on both FAT
# partitions, and debugfs presence checks.

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
KERNEL_POC=$(cd -- "${SCRIPT_DIR}/.." && pwd)
REPO_ROOT=$(cd -- "${KERNEL_POC}/../.." && pwd)

SIZE="256M"
MODE="auto"
OUT_IMG="${KERNEL_POC}/build/lexos.img"
RESOLUTION="1920x1080x32"
KERNEL_ELF="${KERNEL_ELF:-}"
LEXFSD_ELF="${LEXFSD_ELF:-}"
LEXINIT_ELF="${LEXINIT_ELF:-}"
INITRD="${INITRD:-}"
ROOTFS_EXTRA=""
LEXCFG_CONFFILE=""
MST_KERNEL="${MST_KERNEL:-}"
MST_INITRD="${MST_INITRD:-}"
MST_VFIO_BDF="${MST_VFIO_BDF:-}"
MST_APPLIANCE_DIR=""
BUILD_MST_INITRD=0
CHECK_ONLY=0
FBSIM=0
DIAG_PAUSE=0
REQUIRE_LOGIN=0
AUTOLOGIN_USER="lex"
USER_PASS="lex"
SKIPPED=()

usage() { sed -n '4,45p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
log() { echo "[lexos] $*"; }
die() { echo "[lexos] ERROR: $*" >&2; exit 1; }
skip_item() {
    SKIPPED+=("$1")
    log "SKIP $1: $2"
}

while [ $# -gt 0 ]; do
    case "$1" in
        --size) [ $# -ge 2 ] || die "--size needs a value"; SIZE="$2"; shift 2 ;;
        --size=*) SIZE="${1#*=}"; shift ;;
        --mode) [ $# -ge 2 ] || die "--mode needs a value"; MODE="$2"; shift 2 ;;
        --mode=*) MODE="${1#*=}"; shift ;;
        --out) [ $# -ge 2 ] || die "--out needs a value"; OUT_IMG="$2"; shift 2 ;;
        --out=*) OUT_IMG="${1#*=}"; shift ;;
        --resolution) [ $# -ge 2 ] || die "--resolution needs a value"; RESOLUTION="$2"; shift 2 ;;
        --resolution=*) RESOLUTION="${1#*=}"; shift ;;
        --kernel-elf) [ $# -ge 2 ] || die "--kernel-elf needs a value"; KERNEL_ELF="$2"; shift 2 ;;
        --kernel-elf=*) KERNEL_ELF="${1#*=}"; shift ;;
        --lexfsd-elf) [ $# -ge 2 ] || die "--lexfsd-elf needs a value"; LEXFSD_ELF="$2"; shift 2 ;;
        --lexfsd-elf=*) LEXFSD_ELF="${1#*=}"; shift ;;
        --lexinit-elf) [ $# -ge 2 ] || die "--lexinit-elf needs a value"; LEXINIT_ELF="$2"; shift 2 ;;
        --lexinit-elf=*) LEXINIT_ELF="${1#*=}"; shift ;;
        --initrd) [ $# -ge 2 ] || die "--initrd needs a value"; INITRD="$2"; shift 2 ;;
        --initrd=*) INITRD="${1#*=}"; shift ;;
        --rootfs-dir) [ $# -ge 2 ] || die "--rootfs-dir needs a value"; ROOTFS_EXTRA="$2"; shift 2 ;;
        --rootfs-dir=*) ROOTFS_EXTRA="${1#*=}"; shift ;;
        --lexcfg-conffile) [ $# -ge 2 ] || die "--lexcfg-conffile needs a value"; LEXCFG_CONFFILE="$2"; shift 2 ;;
        --lexcfg-conffile=*) LEXCFG_CONFFILE="${1#*=}"; shift ;;
        --mst-kernel) [ $# -ge 2 ] || die "--mst-kernel needs a value"; MST_KERNEL="$2"; shift 2 ;;
        --mst-kernel=*) MST_KERNEL="${1#*=}"; shift ;;
        --mst-initrd) [ $# -ge 2 ] || die "--mst-initrd needs a value"; MST_INITRD="$2"; shift 2 ;;
        --mst-initrd=*) MST_INITRD="${1#*=}"; shift ;;
        --mst-vfio-bdf) [ $# -ge 2 ] || die "--mst-vfio-bdf needs a value"; MST_VFIO_BDF="$2"; shift 2 ;;
        --mst-vfio-bdf=*) MST_VFIO_BDF="${1#*=}"; shift ;;
        --with-mst-appliance) [ $# -ge 2 ] || die "--with-mst-appliance needs a value"; MST_APPLIANCE_DIR="$2"; shift 2 ;;
        --with-mst-appliance=*) MST_APPLIANCE_DIR="${1#*=}"; shift ;;
        --build-mst-initrd) BUILD_MST_INITRD=1; shift ;;
        --fbsim) FBSIM=1; shift ;;
        --diag-pause) DIAG_PAUSE=1; shift ;;
        --require-login) REQUIRE_LOGIN=1; shift ;;
        --autologin) [ $# -ge 2 ] || die "--autologin needs a value"; AUTOLOGIN_USER="$2"; REQUIRE_LOGIN=0; shift 2 ;;
        --autologin=*) AUTOLOGIN_USER="${1#*=}"; REQUIRE_LOGIN=0; shift ;;
        --user-pass) [ $# -ge 2 ] || die "--user-pass needs a value"; USER_PASS="$2"; shift 2 ;;
        --user-pass=*) USER_PASS="${1#*=}"; shift ;;
        --check) CHECK_ONLY=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1 (try --help)" ;;
    esac
done

if [[ ! "$SIZE" =~ ^([0-9]+)([MmGg])$ ]]; then
    die "invalid --size '$SIZE' (expected e.g. 256M, 512M, 2G)"
fi
SIZE_NUM="${BASH_REMATCH[1]}"
if [[ "${BASH_REMATCH[2]}" == [Gg] ]]; then
    TOTAL_MB=$((10#$SIZE_NUM * 1024))
else
    TOTAL_MB=$((10#$SIZE_NUM))
fi
[ "$TOTAL_MB" -ge 256 ] && [ "$TOTAL_MB" -le 2048 ] || die "--size must be between 256M and 2G (got ${TOTAL_MB}M)"
case "$MODE" in auto|desktop|server) ;; *) die "invalid --mode '$MODE' (expected auto|desktop|server)" ;; esac
if [[ ! "$RESOLUTION" =~ ^[0-9]+x[0-9]+x[0-9]+$ ]]; then
    die "invalid --resolution '$RESOLUTION' (expected WxHxB, e.g. 1920x1080x32)"
fi
if [[ ! "$AUTOLOGIN_USER" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
    die "invalid --autologin user '$AUTOLOGIN_USER'"
fi

export LXL_LIB="${LXL_LIB:-${REPO_ROOT}/lexell/lib}"
export LEXELLC="${LEXELLC:-${REPO_ROOT}/lexell/compiler/out/lxlc}"
GIT_COMMON="$(git -C "${REPO_ROOT}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
MAIN_ROOT=""
if [ -n "${GIT_COMMON}" ]; then MAIN_ROOT="$(dirname -- "${GIT_COMMON}")"; fi
if [ ! -x "${LEXELLC}" ] && [ -n "${MAIN_ROOT}" ] && [ -x "${MAIN_ROOT}/lexell/compiler/out/lxlc" ]; then
    export LEXELLC="${MAIN_ROOT}/lexell/compiler/out/lxlc"
fi
if [ ! -x "${LEXELLC}" ] && command -v lxlc >/dev/null 2>&1; then
    export LEXELLC="$(command -v lxlc)"
fi
AS="${AS:-as}"
LD="${LD:-ld}"
MUSL_GCC="${MUSL_GCC:-musl-gcc}"
LIMINE_EFI="${LIMINE_EFI:-}"
if [ -z "${LIMINE_EFI}" ]; then
    for cand in \
        /usr/share/limine/BOOTX64.EFI \
        /usr/share/limine/BOOTX64.EFI.efi \
        /usr/lib/limine/BOOTX64.EFI \
        /usr/local/share/limine/BOOTX64.EFI; do
        if [ -f "${cand}" ]; then LIMINE_EFI="${cand}"; break; fi
    done
fi

WORK_DIR="$(mktemp -d -t lexos-image-XXXXXX)"
cleanup() { rm -rf "${WORK_DIR}"; }
trap cleanup EXIT INT TERM

validate_image() {
    local img="$1"
    local vdir="${WORK_DIR}/verify"
    [ -f "${img}" ] || die "image not found: ${img}"
    mkdir -p "${vdir}"
    log "validating ${img}"
    sfdisk --verify "${img}" >/dev/null || die "sfdisk --verify failed for ${img}"
    local dump
    dump="$(sfdisk -d "${img}")"
    grep -q 'name="EFI System"' <<<"${dump}" || die "GPT missing EFI System partition"
    grep -q 'name="LexOSRoot"' <<<"${dump}" || die "GPT missing LexOSRoot partition"
    grep -q 'name="LEXCFG"' <<<"${dump}" || die "GPT missing LEXCFG partition"

    local p1_line p2_line p3_line
    p1_line="$(grep 'name="EFI System"' <<<"${dump}")"
    p2_line="$(grep 'name="LexOSRoot"' <<<"${dump}")"
    p3_line="$(grep 'name="LEXCFG"' <<<"${dump}")"
    local p1_start p1_size p2_start p2_size p3_start p3_size
    p1_start="$(sed -n 's/.*start=[[:space:]]*\([0-9]*\).*/\1/p' <<<"${p1_line}")"
    p1_size="$(sed -n 's/.*size=[[:space:]]*\([0-9]*\).*/\1/p' <<<"${p1_line}")"
    p2_start="$(sed -n 's/.*start=[[:space:]]*\([0-9]*\).*/\1/p' <<<"${p2_line}")"
    p2_size="$(sed -n 's/.*size=[[:space:]]*\([0-9]*\).*/\1/p' <<<"${p2_line}")"
    p3_start="$(sed -n 's/.*start=[[:space:]]*\([0-9]*\).*/\1/p' <<<"${p3_line}")"
    p3_size="$(sed -n 's/.*size=[[:space:]]*\([0-9]*\).*/\1/p' <<<"${p3_line}")"
    [ -n "${p1_start}" ] && [ -n "${p2_start}" ] && [ -n "${p3_start}" ] || die "cannot parse GPT partition table"

    dd if="${img}" of="${vdir}/part1.img" bs=512 skip="${p1_start}" count="${p1_size}" conv=sparse status=none
    dd if="${img}" of="${vdir}/part2.img" bs=512 skip="${p2_start}" count="${p2_size}" conv=sparse status=none
    dd if="${img}" of="${vdir}/part3.img" bs=512 skip="${p3_start}" count="${p3_size}" conv=sparse status=none

    if e2fsck -fn "${vdir}/part2.img" >"${vdir}/e2fsck.log" 2>&1; then
        log "e2fsck -fn part2: clean (exit 0)"
    else
        local rc=$?
        cat "${vdir}/e2fsck.log" >&2
        die "e2fsck -fn failed (exit ${rc})"
    fi
    if command -v fsck.fat >/dev/null 2>&1; then
        local fat
        for fat in part1 part3; do
            if fsck.fat -n "${vdir}/${fat}.img" >"${vdir}/fsck_${fat}.log" 2>&1; then
                log "fsck.fat -n ${fat}: clean"
            else
                cat "${vdir}/fsck_${fat}.log" >&2
                die "fsck.fat failed on ${fat}"
            fi
        done
    fi
    for req in /etc/lexos.yaml /etc/passwd /etc/group /etc/shadow \
               /usr/bin/lxlc /usr/lib/lexell/lib/fs.lxl \
               /usr/bin/eza /usr/bin/htop /usr/bin/zoxide \
               /usr/bin/lexplex /usr/bin/lexui-host /usr/bin/lexlogin \
               /usr/share/lexdesk/backgrounds/tokyo-night/1-default.qoi \
               /usr/share/lexdesk/backgrounds/tokyo-night/2-alt.qoi \
               /usr/share/lexdesk/backgrounds/flexoki-light/1-default.qoi \
               /home/lex/.config/lexdesk/config.yaml \
               /home/lex/.config/lexdesk/config.toml \
               /home/guest /var/lexcas; do
        debugfs -R "stat ${req}" "${vdir}/part2.img" >/dev/null 2>&1 \
            || die "rootfs missing ${req}"
    done

    # Verify initrd.tar has zero .so / ld-linux* files and all core binaries are static ELFs.
    python3 - "${vdir}/part1.img" "${vdir}/part2.img" "${vdir}" <<'PYCHECK' || die "static ELF / initrd validation failed"
import gzip, io, os, struct, subprocess, sys, tarfile
from pathlib import Path

p1 = Path(sys.argv[1]).read_bytes()
p2 = sys.argv[2]
vdir = Path(sys.argv[3])

# Minimal FAT32 reader for part1.img (ESP)
bps, spc, rsvd, nfats = struct.unpack_from("<HBHB", p1, 11)
fatsz, = struct.unpack_from("<I", p1, 36)
root_clus, = struct.unpack_from("<I", p1, 44)
fat_off = rsvd * bps
data_off = (rsvd + nfats * fatsz) * bps
clus_sz = bps * spc

def read_chain(start_clus, size=None):
    out = bytearray()
    c = start_clus & 0x0FFFFFFF
    seen = set()
    while 2 <= c < 0x0FFFFFF8 and c not in seen:
        seen.add(c)
        off = data_off + (c - 2) * clus_sz
        out.extend(p1[off:off + clus_sz])
        c, = struct.unpack_from("<I", p1, fat_off + c * 4)
        c &= 0x0FFFFFFF
    return bytes(out[:size] if size is not None else out)

def list_fat_dir(clus):
    raw = read_chain(clus)
    entries = {}
    lfn = {}
    for i in range(0, len(raw), 32):
        ent = raw[i:i + 32]
        if len(ent) < 32 or ent[0] == 0x00:
            break
        if ent[0] == 0xE5:
            lfn.clear()
            continue
        attr = ent[11]
        if attr == 0x0F:
            seq = ent[0] & 0x1F
            chars = []
            for o in (1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30):
                u, = struct.unpack_from("<H", ent, o)
                if u == 0x0000 or u == 0xFFFF:
                    break
                chars.append(chr(u))
            lfn[seq] = "".join(chars)
            continue
        if attr & 0x08:
            lfn.clear()
            continue
        if lfn:
            name = "".join(lfn[k] for k in sorted(lfn))
            lfn.clear()
        else:
            stem = ent[0:8].decode("ascii", errors="ignore").rstrip()
            ext = ent[8:11].decode("ascii", errors="ignore").rstrip()
            name = f"{stem}.{ext}" if ext else stem
        hi, = struct.unpack_from("<H", ent, 20)
        lo, = struct.unpack_from("<H", ent, 26)
        fclus = (hi << 16) | lo
        fsize, = struct.unpack_from("<I", ent, 28)
        entries[name.lower()] = (name, attr, fclus, fsize)
    return entries

def fat_read_file(path):
    parts = [x for x in path.strip("/").split("/") if x]
    cur = root_clus
    for idx, part in enumerate(parts):
        ents = list_fat_dir(cur)
        hit = ents.get(part.lower())
        if not hit:
            return None
        _, attr, fclus, fsize = hit
        if idx == len(parts) - 1:
            return read_chain(fclus, fsize)
        if not (attr & 0x10):
            return None
        cur = fclus
    return None

def has_pt_interp(data):
    if len(data) < 64 or data[:4] != b"\x7fELF" or data[4] != 2:
        raise RuntimeError("not an ELF64 executable")
    phoff, = struct.unpack_from("<Q", data, 32)
    phentsize, phnum = struct.unpack_from("<HH", data, 54)
    for i in range(phnum):
        ptype, = struct.unpack_from("<I", data, phoff + i * phentsize)
        if ptype == 3:  # PT_INTERP
            return True
    return False

# 1. Verify initrd.tar has zero .so / ld-linux* entries
initrd = fat_read_file("/boot/initrd.tar")
if initrd is None:
    raise SystemExit("ESP missing /boot/initrd.tar")
bad_initrd = []
initrd_names = []
with tarfile.open(fileobj=io.BytesIO(initrd), mode="r:*") as tf:
    for m in tf.getmembers():
        initrd_names.append(m.name)
        base = os.path.basename(m.name)
        if ".so" in base or "ld-linux" in base or "ld-musl" in base:
            bad_initrd.append(m.name)
if bad_initrd:
    raise SystemExit(f"initrd.tar contains dynamic loader / shared libraries: {bad_initrd}")
print(f"[lexos] initrd.tar check: clean ({len(initrd)} bytes, {len(initrd_names)} entries, 0 .so/ld-linux)")

# 2. Verify ESP boot ELFs are static
failures = []
for esp_elf in ("/boot/lexinit.elf", "/boot/lexfsd.elf"):
    data = fat_read_file(esp_elf)
    if data is None:
        failures.append(f"ESP missing {esp_elf}")
    elif has_pt_interp(data):
        failures.append(f"ESP {esp_elf} has PT_INTERP (not static)")

# 3. Verify core rootfs binaries are static ELFs
core_bins = [
    "/bin/mini_sh", "/bin/lexpoweroff",
    "/usr/bin/busybox", "/usr/bin/lxlc",
    "/usr/bin/lexui-host", "/usr/bin/lexui-ctl", "/usr/bin/lexui_taskman", "/usr/bin/lexui_htop",
    "/usr/bin/lexlogin",
    "/usr/bin/sqlstudio", "/usr/bin/lexpkg", "/usr/bin/lexrun",
    "/usr/bin/htop", "/usr/bin/eza", "/usr/bin/zoxide", "/usr/bin/cmark",
    "/usr/bin/lexctl", "/usr/bin/jq", "/usr/bin/psql", "/usr/bin/httpd",
    "/usr/bin/xhci_drv", "/usr/bin/e1000e_drv", "/usr/bin/igc_drv",
    "/usr/bin/hda_drv", "/usr/bin/lexaudiod", "/usr/bin/lexaudio-ctl", "/usr/bin/lexaudio_oss",
    "/usr/bin/lexvmm", "/usr/bin/modeset_helper",
]
checked = 0
for bp in core_bins:
    tmp = vdir / ("chk_" + bp.strip("/").replace("/", "_"))
    r = subprocess.run(["debugfs", "-R", f"dump {bp} {tmp}", p2], capture_output=True, text=True)
    if r.returncode != 0 or not tmp.exists() or tmp.stat().st_size == 0:
        failures.append(f"rootfs missing {bp}")
        continue
    data = tmp.read_bytes()
    tmp.unlink(missing_ok=True)
    try:
        if has_pt_interp(data):
            failures.append(f"rootfs {bp} has PT_INTERP (not static)")
        else:
            checked += 1
    except Exception as e:
        failures.append(f"rootfs {bp}: {e}")

if failures:
    for f in failures:
        print(f"[lexos] FAIL: {f}", file=sys.stderr)
    raise SystemExit(1)
print(f"[lexos] static ELF check: {checked + 2}/{len(core_bins) + 2} core binaries verified static (0 PT_INTERP)")

# 3b. Verify full-tree ext4 multi-user ownership & permissions via debugfs ls -p
import re
from collections import deque

def debugfs_ls_p(img_path, dir_spec):
    r = subprocess.run(["debugfs", "-R", f"ls -p {dir_spec}", img_path], capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(f"debugfs ls -p {dir_spec} failed: {r.stderr}")
    bad_err = [ln for ln in r.stderr.splitlines() if ln.strip() and not re.match(r"^debugfs\s+\d", ln.strip())]
    if bad_err:
        raise SystemExit(f"debugfs ls -p {dir_spec} stderr error: {bad_err}")
    ents = []
    for ln in r.stdout.splitlines():
        if not ln.startswith("/") or not ln.endswith("/"):
            continue
        parts = ln.split("/")
        # /<ino>/<mode_oct>/<uid>/<gid>/<name>/<size>/
        if len(parts) < 8:
            continue
        ino = int(parts[1])
        mode = int(parts[2], 8)
        uid = int(parts[3])
        gid = int(parts[4])
        name = "/".join(parts[5:-2])
        ents.append((ino, mode, uid, gid, name))
    return ents

def check_ext4_stat(path, exp_uid, exp_gid, exp_mode=None):
    r = subprocess.run(["debugfs", "-R", f"stat {path}", p2], capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(f"debugfs stat {path} failed")
    out = r.stdout
    m_ug = re.search(r"User:\s*(\d+)\s+Group:\s*(\d+)", out)
    m_md = re.search(r"Mode:\s*0([0-7]+)", out)
    if not m_ug or not m_md:
        raise SystemExit(f"could not parse debugfs stat for {path}:\n{out}")
    uid, gid = int(m_ug.group(1)), int(m_ug.group(2))
    mode = int(m_md.group(1), 8)
    if uid != exp_uid or gid != exp_gid:
        raise SystemExit(f"{path} owner is {uid}:{gid}, expected {exp_uid}:{exp_gid}")
    if exp_mode is not None and (mode & 0o7777) != exp_mode:
        raise SystemExit(f"{path} mode is {oct(mode & 0o7777)}, expected {oct(exp_mode)}")

# Walk entire ext4 tree by inode (never following symlinks) and verify every inode's uid/gid.
visited_dirs = set()
checked_inodes = {}
q = deque([("/", 2)])
while q:
    cur_path, cur_ino = q.popleft()
    if cur_ino in visited_dirs:
        continue
    visited_dirs.add(cur_ino)
    for ino, mode, uid, gid, name in debugfs_ls_p(p2, f"<{cur_ino}>"):
        if name == "..":
            continue
        if name == ".":
            rel = cur_path
        else:
            rel = ("/" + name) if cur_path == "/" else (cur_path + "/" + name)
        if rel == "/home/lex" or rel.startswith("/home/lex/"):
            exp_u, exp_g = 1000, 1000
        elif rel == "/home/guest" or rel.startswith("/home/guest/"):
            exp_u, exp_g = 1001, 1001
        else:
            exp_u, exp_g = 0, 0
        if uid != exp_u or gid != exp_g:
            raise SystemExit(
                f"ext4 ownership violation: {rel} (inode {ino}, mode {oct(mode)}) "
                f"owned by {uid}:{gid}, expected {exp_u}:{exp_g}"
            )
        checked_inodes[ino] = rel
        if name != "." and (mode & 0o170000) == 0o040000:
            q.append((rel, ino))

check_ext4_stat("/etc/shadow", 0, 0, 0o600)
check_ext4_stat("/root", 0, 0, 0o700)
check_ext4_stat("/home/lex", 1000, 1000, 0o750)
check_ext4_stat("/home/guest", 1001, 1001, 0o700)
check_ext4_stat("/tmp", 0, 0, 0o1777)
check_ext4_stat("/usr/bin/lexlogin", 0, 0)
print(
    f"[lexos] ext4 ownership check: {len(checked_inodes)}/{len(checked_inodes)} inodes verified "
    "(/etc/shadow=0600 0:0, /root=0700 0:0, /home/lex=0750 1000:1000, /home/guest=0700 1001:1001, all system=0:0)"
)

# 4. Verify optional MST LPAR appliance artifacts if configured in /etc/lexos.yaml
yaml_tmp = vdir / "chk_lexos.yaml"
r = subprocess.run(["debugfs", "-R", f"dump /etc/lexos.yaml {yaml_tmp}", p2], capture_output=True, text=True)
if r.returncode == 0 and yaml_tmp.exists():
    mst_k = ""
    mst_i = ""
    for ln in yaml_tmp.read_text(errors="replace").splitlines():
        s = ln.strip()
        if s.startswith("mst_kernel:"):
            mst_k = s.split(":", 1)[1].strip().strip('"').strip("'")
        elif s.startswith("mst_initrd:"):
            mst_i = s.split(":", 1)[1].strip().strip('"').strip("'")
    yaml_tmp.unlink(missing_ok=True)
    if mst_k or mst_i:
        if not mst_k or not mst_i:
            raise SystemExit(f"incomplete MST LPAR config in /etc/lexos.yaml: mst_kernel={mst_k!r} mst_initrd={mst_i!r}")
        k_tmp = vdir / "chk_mst_vmlinuz"
        i_tmp = vdir / "chk_mst_initrd"
        rk = subprocess.run(["debugfs", "-R", f"dump {mst_k} {k_tmp}", p2], capture_output=True, text=True)
        ri = subprocess.run(["debugfs", "-R", f"dump {mst_i} {i_tmp}", p2], capture_output=True, text=True)
        if rk.returncode != 0 or not k_tmp.exists() or k_tmp.stat().st_size == 0:
            raise SystemExit(f"rootfs missing or empty MST kernel {mst_k}")
        if ri.returncode != 0 or not i_tmp.exists() or i_tmp.stat().st_size == 0:
            raise SystemExit(f"rootfs missing or empty MST initrd {mst_i}")
        k_bytes = k_tmp.read_bytes()
        k_size = len(k_bytes)
        i_bytes = i_tmp.read_bytes()
        k_tmp.unlink(missing_ok=True)
        i_tmp.unlink(missing_ok=True)
        if k_size < 0x268 or k_bytes[0x1fe:0x200] != b"\x55\xaa" or k_bytes[0x202:0x206] != b"HdrS":
            raise SystemExit(f"MST kernel {mst_k} is not a valid Linux x86-64 bzImage (missing 0x55aa/HdrS)")
        try:
            raw_cpio = gzip.decompress(i_bytes)
        except Exception as e:
            raise SystemExit(f"MST initrd {mst_i} invalid gzip: {e}")
        pos = 0
        cpio_entries = {}
        saw_trailer = False
        while pos + 110 <= len(raw_cpio):
            if raw_cpio[pos:pos + 6] != b"070701":
                raise SystemExit(f"MST initrd {mst_i} bad cpio newc magic at {pos}")
            mode = int(raw_cpio[pos + 14:pos + 22], 16)
            fsize = int(raw_cpio[pos + 54:pos + 62], 16)
            nsize = int(raw_cpio[pos + 94:pos + 102], 16)
            nstart = pos + 110
            nend = nstart + nsize
            dstart = (nend + 3) & ~3
            dend = dstart + fsize
            if nend > len(raw_cpio) or dend > len(raw_cpio):
                raise SystemExit(f"MST initrd {mst_i} truncated cpio entry at offset {pos}")
            name = raw_cpio[nstart:nend].rstrip(b"\x00").decode("utf-8", errors="replace")
            if name == "TRAILER!!!":
                saw_trailer = True
                break
            cpio_entries[name] = (mode, raw_cpio[dstart:dend])
            pos = (dend + 3) & ~3
        if not saw_trailer:
            raise SystemExit(f"MST initrd {mst_i} missing CPIO TRAILER!!!")
        if "init" not in cpio_entries:
            raise SystemExit(f"MST initrd {mst_i} missing /init")
        init_mode, init_data = cpio_entries["init"]
        if (init_mode & 0o111) == 0:
            raise SystemExit(f"MST initrd {mst_i} /init is not executable (mode={oct(init_mode)})")
        if has_pt_interp(init_data):
            raise SystemExit(f"MST initrd {mst_i} /init has PT_INTERP (not static)")
        e_machine, = struct.unpack_from("<H", init_data, 18)
        if e_machine != 62:
            raise SystemExit(f"MST initrd {mst_i} /init e_machine={e_machine}, expected 62 (x86_64)")
        print(f"[lexos] MST LPAR appliance check: clean ({mst_k}={k_size}B bzImage, {mst_i}={len(i_bytes)}B, /init static x86_64 ELF)")
PYCHECK

    debugfs -R "ls -l /usr/bin" "${vdir}/part2.img" >"${vdir}/usrbin.ls" 2>/dev/null
    log "rootfs files in /usr/bin: $(wc -l <"${vdir}/usrbin.ls") entries"
    echo "  partitions: p1=${p1_start}+${p1_size} (ESP, FAT32) p2=${p2_start}+${p2_size} (ext4 4K) p3=${p3_start}+${p3_size} (LEXCFG, FAT32)"
    echo "  e2fsck -fn: exit 0"
}

if [ "${CHECK_ONLY}" -eq 1 ]; then
    validate_image "${OUT_IMG}"
    exit 0
fi

[ -f "${LIMINE_EFI}" ] || die "missing Limine UEFI bootloader at ${LIMINE_EFI} (set LIMINE_EFI)"
if [ -n "${KERNEL_ELF}" ] && [ ! -f "${KERNEL_ELF}" ]; then die "--kernel-elf not found: ${KERNEL_ELF}"; fi
if [ -n "${LEXFSD_ELF}" ] && [ ! -f "${LEXFSD_ELF}" ]; then die "--lexfsd-elf not found: ${LEXFSD_ELF}"; fi
if [ -n "${LEXINIT_ELF}" ] && [ ! -f "${LEXINIT_ELF}" ]; then die "--lexinit-elf not found: ${LEXINIT_ELF}"; fi
if [ -n "${INITRD}" ] && [ ! -f "${INITRD}" ]; then die "--initrd not found: ${INITRD}"; fi
if [ -n "${ROOTFS_EXTRA}" ] && [ ! -d "${ROOTFS_EXTRA}" ]; then die "--rootfs-dir not a directory: ${ROOTFS_EXTRA}"; fi
if [ -n "${LEXCFG_CONFFILE}" ] && [ ! -f "${LEXCFG_CONFFILE}" ]; then die "--lexcfg-conffile not found: ${LEXCFG_CONFFILE}"; fi
if [ -n "${MST_APPLIANCE_DIR}" ]; then
    [ -d "${MST_APPLIANCE_DIR}" ] || die "--with-mst-appliance not a directory: ${MST_APPLIANCE_DIR}"
    MST_FOUND_ANY=0
    if [ -f "${MST_APPLIANCE_DIR}/mst-vmlinuz" ]; then
        MST_FOUND_ANY=1
        if [ -z "${MST_KERNEL}" ]; then MST_KERNEL="${MST_APPLIANCE_DIR}/mst-vmlinuz"; fi
    fi
    if [ -f "${MST_APPLIANCE_DIR}/mst-initrd.cpio.gz" ]; then
        MST_FOUND_ANY=1
        if [ -z "${MST_INITRD}" ]; then MST_INITRD="${MST_APPLIANCE_DIR}/mst-initrd.cpio.gz"; fi
    fi
    if [ "${MST_FOUND_ANY}" -eq 0 ]; then
        die "--with-mst-appliance '${MST_APPLIANCE_DIR}' contains neither mst-vmlinuz nor mst-initrd.cpio.gz"
    fi
fi
if [ "${BUILD_MST_INITRD}" -eq 1 ] && [ -z "${MST_INITRD}" ]; then
    log "building MST appliance initramfs via build_mst_appliance.sh --initrd-only"
    bash "${SCRIPT_DIR}/build_mst_appliance.sh" --initrd-only --out-dir "${WORK_DIR}/mst-appliance" \
        || die "build_mst_appliance.sh --initrd-only failed"
    MST_INITRD="${WORK_DIR}/mst-appliance/mst-initrd.cpio.gz"
fi
if [ -n "${MST_KERNEL}" ] && [ ! -f "${MST_KERNEL}" ]; then die "--mst-kernel not found: ${MST_KERNEL}"; fi
if [ -n "${MST_INITRD}" ] && [ ! -f "${MST_INITRD}" ]; then die "--mst-initrd not found: ${MST_INITRD}"; fi
if [ -n "${MST_VFIO_BDF}" ] && [[ ! "${MST_VFIO_BDF}" =~ ^([0-9a-fA-F]{4}:)?[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7]$ ]]; then
    die "invalid --mst-vfio-bdf '${MST_VFIO_BDF}' (expected BB:DD.F or SSSS:BB:DD.F)"
fi

ESP_ROOT="${WORK_DIR}/esp"
PART2_ROOT="${WORK_DIR}/rootfs"
LEXCFG_ROOT="${WORK_DIR}/lexcfg"
mkdir -p "${ESP_ROOT}/EFI/BOOT" "${ESP_ROOT}/boot" "${LEXCFG_ROOT}"
mkdir -p \
    "${PART2_ROOT}/bin" "${PART2_ROOT}/usr/bin" "${PART2_ROOT}/usr/lib/lexell/lib" \
    "${PART2_ROOT}/etc" "${PART2_ROOT}/home/lex/.config/lexdesk" "${PART2_ROOT}/home/guest" \
    "${PART2_ROOT}/usr/share/fonts" \
    "${PART2_ROOT}/var/lexcas/chunks" "${PART2_ROOT}/var/lexcas/manifests" \
    "${PART2_ROOT}/var/lexcas/bin" "${PART2_ROOT}/var/lexcas/r" \
    "${PART2_ROOT}/var/lexcas/files" "${PART2_ROOT}/var/lexcas/pkgs" \
    "${PART2_ROOT}/tmp" "${PART2_ROOT}/proc" "${PART2_ROOT}/sys" "${PART2_ROOT}/dev" \
    "${PART2_ROOT}/run" "${PART2_ROOT}/root" "${PART2_ROOT}/var/log" "${PART2_ROOT}/opt"

# ---- ESP: Limine + kernel/lexinit/lexfsd modules ---------------------------
cp "${LIMINE_EFI}" "${ESP_ROOT}/EFI/BOOT/BOOTX64.EFI"
if [ "${FBSIM}" -eq 1 ]; then
    printf 'LexOS fbsim test hook\0' > "${ESP_ROOT}/boot/fbsim.bin"
fi

if [ -n "${KERNEL_ELF}" ]; then
    cp "${KERNEL_ELF}" "${ESP_ROOT}/boot/kernel.elf"
    KERNEL_SOURCE="${KERNEL_ELF}"
    log "kernel.elf <- ${KERNEL_ELF}"
else
    [ -x "${LEXELLC}" ] || die "lxlc not found for kernel build (set LEXELLC or --kernel-elf)"
    log "building kernel with scripts/build_and_run_qemu.sh --link-only --emit-obj"
    if ! (cd "${KERNEL_POC}" && LEXELLC="${LEXELLC}" LXL_LIB="${LXL_LIB}" \
            bash scripts/build_and_run_qemu.sh --link-only --emit-obj >"${WORK_DIR}/kernel_build.log" 2>&1); then
        tail -40 "${WORK_DIR}/kernel_build.log" >&2
        die "kernel build failed (log above)"
    fi
    KBUILD_DIR="${BUILD_DIR:-${KERNEL_POC}/build}"
    [ -f "${KBUILD_DIR}/iso_root/boot/kernel.elf" ] || die "kernel build produced no ${KBUILD_DIR}/iso_root/boot/kernel.elf"
    cp "${KBUILD_DIR}/iso_root/boot/kernel.elf" "${ESP_ROOT}/boot/kernel.elf"
    KERNEL_SOURCE="build_and_run_qemu.sh --link-only --emit-obj"
    log "kernel.elf built ($(stat -c%s "${ESP_ROOT}/boot/kernel.elf") bytes)"
fi

if [ -n "${LEXFSD_ELF}" ]; then
    cp "${LEXFSD_ELF}" "${ESP_ROOT}/boot/lexfsd.elf"
    log "lexfsd.elf <- ${LEXFSD_ELF}"
else
    log "compiling lexfsd.elf (musl-gcc -static)"
    "${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/lexfsd.c" -o "${ESP_ROOT}/boot/lexfsd.elf" \
        || die "lexfsd.c build failed"
fi
chmod 0755 "${ESP_ROOT}/boot/lexfsd.elf"

if [ -n "${LEXINIT_ELF}" ]; then
    cp "${LEXINIT_ELF}" "${ESP_ROOT}/boot/lexinit.elf"
    LEXINIT_SOURCE="${LEXINIT_ELF}"
    log "lexinit.elf <- ${LEXINIT_ELF}"
elif [ -f "${KERNEL_POC}/userspace/lexinit.lxl" ] && [ -x "${LEXELLC}" ]; then
    if LXL_LIB="${LXL_LIB}" "${LEXELLC}" "${KERNEL_POC}/userspace/lexinit.lxl" \
            --native -O -L "${LXL_LIB}" -o "${ESP_ROOT}/boot/lexinit.elf" \
            >"${WORK_DIR}/lexinit_build.log" 2>&1; then
        LEXINIT_SOURCE="userspace/lexinit.lxl (lxlc --native)"
        log "lexinit.elf compiled from userspace/lexinit.lxl"
    else
        echo "[lexos] WARN: userspace/lexinit.lxl did not compile; falling back to lexinit.c" >&2
        tail -10 "${WORK_DIR}/lexinit_build.log" >&2 || true
        "${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/lexinit.c" -o "${ESP_ROOT}/boot/lexinit.elf" \
            || die "lexinit.c fallback build failed"
        LEXINIT_SOURCE="userspace/lexinit.c (fallback; lexinit.lxl compile failed)"
    fi
else
    log "userspace/lexinit.lxl not present; compiling lexinit.c fallback"
    "${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/lexinit.c" -o "${ESP_ROOT}/boot/lexinit.elf" \
        || die "lexinit.c build failed"
    LEXINIT_SOURCE="userspace/lexinit.c"
fi
chmod 0755 "${ESP_ROOT}/boot/lexinit.elf"
cp "${ESP_ROOT}/boot/lexinit.elf" "${PART2_ROOT}/usr/bin/lexinit"
log "+ /usr/bin/lexinit (boot module copy)"

# ---- LEXCFG partition 3 (16 MiB FAT32, GPT name LEXCFG) ---------------------
if [ -n "${LEXCFG_CONFFILE}" ]; then
    cp "${LEXCFG_CONFFILE}" "${LEXCFG_ROOT}/lexos.conf"
    cp "${LEXCFG_CONFFILE}" "${LEXCFG_ROOT}/lexplex.conf"
else
    : > "${LEXCFG_ROOT}/lexos.conf"
    : > "${LEXCFG_ROOT}/lexplex.conf"
fi
printf 'LexOS LEXCFG config partition (GPT name LEXCFG).\n' > "${LEXCFG_ROOT}/README.txt"

# ---- Rootfs: binaries -------------------------------------------------------
declare -a ARTIFACT_DIRS=()
ARTIFACT_DIRS+=("${REPO_ROOT}/lexell/cmd/out" "${REPO_ROOT}/lexui/out" "${REPO_ROOT}/sqlstudio")
if [ -n "${MAIN_ROOT}" ] && [ "${MAIN_ROOT}" != "${REPO_ROOT}" ]; then
    ARTIFACT_DIRS+=("${MAIN_ROOT}/lexell/cmd/out" "${MAIN_ROOT}/lexui/out" "${MAIN_ROOT}/sqlstudio")
fi
if [ -n "${LEXOS_ARTIFACT_DIRS:-}" ]; then
    IFS=':' read -r -a EXTRA_ART <<<"${LEXOS_ARTIFACT_DIRS}"
    ARTIFACT_DIRS+=("${EXTRA_ART[@]}")
fi

install_exe() {
    local name="$1"; shift
    local cand
    for cand in "$@"; do
        if [ -n "${cand}" ] && [ -f "${cand}" ] && [ -x "${cand}" ]; then
            cp -L "${cand}" "${PART2_ROOT}/usr/bin/${name}"
            chmod 0755 "${PART2_ROOT}/usr/bin/${name}"
            log "+ /usr/bin/${name} (${cand})"
            return 0
        fi
    done
    return 1
}

artifact_candidate() {
    local names=("$@")
    local d nm
    for nm in "${names[@]}"; do
        for d in "${ARTIFACT_DIRS[@]}"; do
            if [ -f "${d}/${nm}" ] && [ -x "${d}/${nm}" ]; then
                printf '%s\n' "${d}/${nm}"
                return 0
            fi
        done
    done
    return 1
}

install_app() {
    local outname="$1"; shift
    local cand
    if cand="$(artifact_candidate "$@")"; then
        install_exe "${outname}" "${cand}"
    else
        skip_item "${outname}" "binary not found in lexell/cmd/out, lexui/out, or sqlstudio"
    fi
}

# Lexell command: compile the worktree's own source first so the image matches
# this branch, falling back to a prebuilt artifact if compilation is unavailable.
install_lxl_cmd() {
    local outname="$1" relsrc="$2"; shift 2
    local cand srcpath
    srcpath="${REPO_ROOT}/${relsrc}"
    if [ -f "${srcpath}" ] && [ -x "${LEXELLC}" ]; then
        if LXL_LIB="${LXL_LIB}" "${LEXELLC}" "${srcpath}" -L "${LXL_LIB}" -O \
                -o "${WORK_DIR}/cmd_${outname}" >"${WORK_DIR}/${outname}_build.log" 2>&1; then
            install_exe "${outname}" "${WORK_DIR}/cmd_${outname}"
            return
        fi
        echo "[lexos] WARN: ${relsrc} compile failed; trying prebuilt artifact" >&2
        tail -5 "${WORK_DIR}/${outname}_build.log" >&2 || true
    fi
    if cand="$(artifact_candidate "$@")"; then
        install_exe "${outname}" "${cand}"
    else
        skip_item "${outname}" "compile failed/unavailable and no prebuilt binary"
    fi
}

# LexUI app: compile the worktree's own source so the image matches this branch,
# falling back to prebuilt artifacts when the compiler or source is unavailable.
install_lexui_app() {
    local outname="$1" relsrc="$2"; shift 2
    local srcpath="${REPO_ROOT}/${relsrc}"
    if [ -f "${srcpath}" ] && [ -x "${LEXELLC}" ]; then
        if LXL_LIB="${LXL_LIB}" "${LEXELLC}" -L "${REPO_ROOT}/lexui/host/plat_lexkernel" -L "${LXL_LIB}" \
                "${srcpath}" -O -o "${WORK_DIR}/lexui_${outname}" >"${WORK_DIR}/${outname}_build.log" 2>&1; then
            install_exe "${outname}" "${WORK_DIR}/lexui_${outname}"
            return
        fi
        echo "[lexos] WARN: ${relsrc} compile failed" >&2
        tail -5 "${WORK_DIR}/${outname}_build.log" >&2 || true
    fi
    install_app "${outname}" "$@"
}

# Self-hosted lxlc + Lexell stdlib closure.
if [ -x "${LEXELLC}" ]; then
    install_exe lxlc "${LEXELLC}" || skip_item "lxlc" "lxlc binary missing"
else
    skip_item "lxlc" "lxlc binary missing"
fi
if [ -d "${REPO_ROOT}/lexell/lib" ]; then
    cp -a "${REPO_ROOT}/lexell/lib/"*.lxl "${PART2_ROOT}/usr/lib/lexell/lib/" 2>/dev/null || true
    log "+ /usr/lib/lexell/lib ($(find "${PART2_ROOT}/usr/lib/lexell/lib" -maxdepth 1 -name '*.lxl' | wc -l) stdlib modules)"
else
    skip_item "lexell/lib" "stdlib directory missing"
fi

# lexpkg: compile the Track 2.2 source with lxlc when available.
LEXPkg_SRC="${REPO_ROOT}/lexell/cmd/lexpkg.lxl"
if [ -f "${LEXPkg_SRC}" ] && [ -x "${LEXELLC}" ]; then
    if LXL_LIB="${LXL_LIB}" "${LEXELLC}" "${LEXPkg_SRC}" -L "${LXL_LIB}" -O -o "${WORK_DIR}/lexpkg.bin" \
            >"${WORK_DIR}/lexpkg_build.log" 2>&1; then
        install_exe lexpkg "${WORK_DIR}/lexpkg.bin"
    else
        echo "[lexos] WARN: lexpkg.lxl compile failed" >&2
        tail -5 "${WORK_DIR}/lexpkg_build.log" >&2 || true
        if cand="$(artifact_candidate lexpkg)"; then install_exe lexpkg "${cand}"; else skip_item "lexpkg" "compile failed and no prebuilt binary"; fi
    fi
else
    if cand="$(artifact_candidate lexpkg)"; then install_exe lexpkg "${cand}"; else skip_item "lexpkg" "source/compiler missing"; fi
fi

# Lexell command built statically via --emit-c + musl-gcc -static (for apps that
# need C/math/POSIX symbols outside the native runtime, e.g. jq).
install_lxl_musl_static() {
    local outname="$1" relsrc="$2"; shift 2
    local srcpath="${REPO_ROOT}/${relsrc}"
    local stub="${WORK_DIR}/lxl_musl_stubs.c"
    if [ ! -f "${stub}" ]; then
        cat > "${stub}" <<'EOF'
#include <stdint.h>
__attribute__((weak)) int64_t lxllib_json_skip_space(const void* s, int64_t pos, int64_t n) { (void)s; (void)pos; (void)n; return -1; }
__attribute__((weak)) int64_t lxllib_json_scan_plain_ascii(const void* s, int64_t pos, int64_t n) { (void)s; (void)pos; (void)n; return -2; }
__attribute__((weak)) int64_t lxllib_json_skip_string(const void* s, int64_t pos, int64_t n) { (void)s; (void)pos; (void)n; return -2; }
__attribute__((weak)) int64_t lxllib_json_skip_container(const void* s, int64_t pos, int64_t n) { (void)s; (void)pos; (void)n; return -2; }
EOF
    fi
    if [ -f "${srcpath}" ] && [ -x "${LEXELLC}" ] && command -v "${MUSL_GCC}" >/dev/null 2>&1; then
        if LXL_LIB="${LXL_LIB}" "${LEXELLC}" "${srcpath}" -L "${LXL_LIB}" --emit-c \
                >"${WORK_DIR}/${outname}.c" 2>"${WORK_DIR}/${outname}_build.log" && \
           "${MUSL_GCC}" -static -O2 -std=gnu11 -fno-strict-aliasing -w \
                "${WORK_DIR}/${outname}.c" "${stub}" -o "${WORK_DIR}/${outname}" -lm \
                >>"${WORK_DIR}/${outname}_build.log" 2>&1; then
            install_exe "${outname}" "${WORK_DIR}/${outname}"
            return
        fi
        echo "[lexos] WARN: ${relsrc} musl-gcc -static build failed; falling back to native lxlc" >&2
        tail -5 "${WORK_DIR}/${outname}_build.log" >&2 || true
    fi
    install_lxl_cmd "${outname}" "${relsrc}" "$@"
}

# Lexell command binaries.
for app in lxa lexdb sqlsh psql httpd cmark lexctl lexrun lexdiag lexnetcfg lexcored lexremote; do
    install_lxl_cmd "${app}" "lexell/cmd/${app}.lxl" "${app}"
done
install_lxl_musl_static jq "lexell/cmd/jq.lxl" jq
install_lxl_cmd lexplex "lexell/kernel-poc/user/lexplex.lxl" lexplex
install_lxl_cmd eza "lexell/cmd/eza.lxl" eza
install_lxl_cmd htop "lexell/cmd/htop.lxl" htop
install_lxl_cmd zoxide "lexell/cmd/zoxide.lxl" zoxide

# LexUI apps (build.sh names the taskman executable "taskman").
install_lexui_app lexui-host lexui/host/main.lxl lexui-host-lexkernel lexui-host
install_lexui_app lexui-ctl lexui/tools/lexui_ctl.lxl lexui-ctl-lexkernel lexui-ctl
install_lexui_app lexui_taskman lexui/apps/lexui_taskman.lxl taskman-lexkernel lexui_taskman taskman
install_lexui_app lexui_lxa lexui/apps/lexui_lxa.lxl lxa-lexkernel lexui_lxa
install_lexui_app lexui_htop lexui/apps/lexui_htop.lxl htop-lexkernel lexui_htop
install_lxl_cmd sqlstudio "sqlstudio/sqlstudio.lxl" sqlstudio

# Ring-3 drivers + lexfsd userspace copy (boot module already in ESP).
if [ -x "${MUSL_GCC}" ] || command -v "${MUSL_GCC}" >/dev/null 2>&1; then
    if install_exe lexfsd "${ESP_ROOT}/boot/lexfsd.elf"; then :; else skip_item "lexfsd" "binary missing"; fi
    for drv in xhci_drv e1000e_drv igc_drv hda_drv lexaudio_oss lexgrowfs; do
        src="${KERNEL_POC}/userspace/${drv}.c"
        if [ -f "${src}" ]; then
            if "${MUSL_GCC}" -static -O2 "${src}" -o "${WORK_DIR}/${drv}" >"${WORK_DIR}/${drv}_build.log" 2>&1; then
                install_exe "${drv}" "${WORK_DIR}/${drv}"
            else
                tail -5 "${WORK_DIR}/${drv}_build.log" >&2 || true
                skip_item "${drv}" "compile failed"
            fi
        else
            skip_item "${drv}" "source missing"
        fi
    done
    # LexAudio server (lexaudiod) and CLI (lexaudio-ctl), both static ELFs
    if [ -f "${KERNEL_POC}/userspace/lexaudiod.c" ]; then
        if "${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/lexaudiod.c" -o "${WORK_DIR}/lexaudiod" -lm >"${WORK_DIR}/lexaudiod_build.log" 2>&1; then
            install_exe "lexaudiod" "${WORK_DIR}/lexaudiod"
        else
            tail -5 "${WORK_DIR}/lexaudiod_build.log" >&2 || true
            skip_item "lexaudiod" "compile failed"
        fi
    fi
    if [ -f "${KERNEL_POC}/userspace/lexaudio_ctl.c" ]; then
        if "${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/lexaudio_ctl.c" -o "${WORK_DIR}/lexaudio-ctl" -lm >"${WORK_DIR}/lexaudio_ctl_build.log" 2>&1; then
            install_exe "lexaudio-ctl" "${WORK_DIR}/lexaudio-ctl"
        else
            tail -5 "${WORK_DIR}/lexaudio_ctl_build.log" >&2 || true
            skip_item "lexaudio-ctl" "compile failed"
        fi
    fi
    # Thin Ring-3 ALSA drop-in shim (/usr/lib/libasound.so.2) for dynamic partition-2 Linux apps
    if [ -f "${KERNEL_POC}/userspace/libasound_lex.c" ] && command -v gcc >/dev/null 2>&1; then
        mkdir -p "${PART2_ROOT}/usr/lib"
        if gcc -shared -fPIC -O2 -Wl,-soname,libasound.so.2 "${KERNEL_POC}/userspace/libasound_lex.c" \
                -o "${PART2_ROOT}/usr/lib/libasound.so.2" >"${WORK_DIR}/libasound_build.log" 2>&1; then
            chmod 0755 "${PART2_ROOT}/usr/lib/libasound.so.2"
            ln -sf libasound.so.2 "${PART2_ROOT}/usr/lib/libasound.so"
            log "+ /usr/lib/libasound.so.2 (Ring-3 ALSA shim)"
        else
            tail -5 "${WORK_DIR}/libasound_build.log" >&2 || true
            skip_item "libasound.so.2" "compile failed"
        fi
    fi
else
    for drv in lexfsd xhci_drv e1000e_drv igc_drv; do skip_item "${drv}" "musl-gcc missing"; done
fi

# Static minimal shell fallback (works on early LexKernel without dynamic loader quirks).
if [ -f "${KERNEL_POC}/userspace/mini_sh.c" ] && command -v "${MUSL_GCC}" >/dev/null 2>&1; then
    if "${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/mini_sh.c" -o "${PART2_ROOT}/bin/mini_sh" >"${WORK_DIR}/mini_sh_build.log" 2>&1; then
        chmod 0755 "${PART2_ROOT}/bin/mini_sh"
        log "+ /bin/mini_sh (static)"
    else
        skip_item "mini_sh" "compile failed"
    fi
else
    skip_item "mini_sh" "mini_sh.c or musl-gcc missing"
fi

# DP 1.4 MST modeset helper (also runs --simulate on LexOS for hot-attach tests).
if [ -f "${KERNEL_POC}/userspace/modeset_helper.c" ] && command -v "${MUSL_GCC}" >/dev/null 2>&1; then
    if "${MUSL_GCC}" -static -O2 -I"${KERNEL_POC}/userspace" "${KERNEL_POC}/userspace/modeset_helper.c" \
            -o "${PART2_ROOT}/usr/bin/modeset_helper" >"${WORK_DIR}/modeset_helper_build.log" 2>&1; then
        chmod 0755 "${PART2_ROOT}/usr/bin/modeset_helper"
        log "+ /usr/bin/modeset_helper (static)"
    else
        skip_item "modeset_helper" "compile failed"
    fi
else
    skip_item "modeset_helper" "modeset_helper.c or musl-gcc missing"
fi

# LexLPAR VMM launcher (optional MST micro-VM; only iGPU BDF passes via LexVFIO).
if [ -f "${KERNEL_POC}/userspace/lexvmm.c" ] && command -v "${MUSL_GCC}" >/dev/null 2>&1; then
    if "${MUSL_GCC}" -static -O2 -I"${KERNEL_POC}/userspace" "${KERNEL_POC}/userspace/lexvmm.c" -o "${PART2_ROOT}/usr/bin/lexvmm" \
            >"${WORK_DIR}/lexvmm_build.log" 2>&1; then
        chmod 0755 "${PART2_ROOT}/usr/bin/lexvmm"
        log "+ /usr/bin/lexvmm (static)"
    else
        skip_item "lexvmm" "compile failed"
    fi
else
    skip_item "lexvmm" "lexvmm.c or musl-gcc missing"
fi

# Optional headless LexLPAR DP 1.4 MST appliance artifacts.
MST_BUNDLED=0
if [ -n "${MST_KERNEL}" ] || [ -n "${MST_INITRD}" ]; then
    mkdir -p "${PART2_ROOT}/usr/lib/lexos/lpar"
    if [ -n "${MST_KERNEL}" ]; then
        cp "${MST_KERNEL}" "${PART2_ROOT}/usr/lib/lexos/lpar/vmlinuz"
        chmod 0644 "${PART2_ROOT}/usr/lib/lexos/lpar/vmlinuz"
        log "+ /usr/lib/lexos/lpar/vmlinuz (${MST_KERNEL})"
    fi
    if [ -n "${MST_INITRD}" ]; then
        cp "${MST_INITRD}" "${PART2_ROOT}/usr/lib/lexos/lpar/initrd.cpio.gz"
        chmod 0644 "${PART2_ROOT}/usr/lib/lexos/lpar/initrd.cpio.gz"
        log "+ /usr/lib/lexos/lpar/initrd.cpio.gz (${MST_INITRD})"
    fi
    if [ -f "${PART2_ROOT}/usr/lib/lexos/lpar/vmlinuz" ] && [ -f "${PART2_ROOT}/usr/lib/lexos/lpar/initrd.cpio.gz" ]; then
        MST_BUNDLED=1
    fi
fi

# Static ACPI S5 poweroff helper for lexinit.
if [ -f "${KERNEL_POC}/userspace/lexpoweroff.c" ] && command -v "${MUSL_GCC}" >/dev/null 2>&1; then
    if "${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/lexpoweroff.c" -o "${PART2_ROOT}/bin/lexpoweroff" >"${WORK_DIR}/lexpoweroff_build.log" 2>&1; then
        chmod 0755 "${PART2_ROOT}/bin/lexpoweroff"
        log "+ /bin/lexpoweroff (static)"
    else
        skip_item "lexpoweroff" "compile failed"
    fi
fi

# Native framebuffer login manager (/usr/bin/lexlogin).
if [ -f "${KERNEL_POC}/userspace/lexlogin.c" ] && command -v "${MUSL_GCC}" >/dev/null 2>&1; then
    if "${MUSL_GCC}" -static -O2 -Wall -Wextra -Werror "${KERNEL_POC}/userspace/lexlogin.c" \
            -o "${PART2_ROOT}/usr/bin/lexlogin" >"${WORK_DIR}/lexlogin_build.log" 2>&1; then
        chmod 0755 "${PART2_ROOT}/usr/bin/lexlogin"
        log "+ /usr/bin/lexlogin (static)"
    else
        tail -10 "${WORK_DIR}/lexlogin_build.log" >&2 || true
        die "lexlogin.c compile failed"
    fi
else
    die "lexlogin.c or musl-gcc missing"
fi

# BusyBox (Lexell port) + hard-linked applets in /bin and /usr/bin.
BUSYBOX_BIN="${BUSYBOX_BIN:-}"
if [ -z "${BUSYBOX_BIN}" ]; then
    if [ -f "${REPO_ROOT}/lexell/busybox/busybox.lxl" ] && [ -x "${LEXELLC}" ]; then
        if command -v "${MUSL_GCC}" >/dev/null 2>&1 && \
           LXL_LIB="${LXL_LIB}" "${LEXELLC}" "${REPO_ROOT}/lexell/busybox/busybox.lxl" \
                -L "${LXL_LIB}" --emit-c >"${WORK_DIR}/busybox.c" 2>"${WORK_DIR}/busybox_build.log" && \
           "${MUSL_GCC}" -static -O2 -std=gnu11 -fno-strict-aliasing -w \
                "${WORK_DIR}/busybox.c" -o "${WORK_DIR}/busybox" -lm \
                >>"${WORK_DIR}/busybox_build.log" 2>&1; then
            BUSYBOX_BIN="${WORK_DIR}/busybox"
            log "compiled static Lexell BusyBox from lexell/busybox/busybox.lxl (musl-gcc -static)"
        elif LXL_LIB="${LXL_LIB}" "${LEXELLC}" "${REPO_ROOT}/lexell/busybox/busybox.lxl" \
                -L "${LXL_LIB}" -O -o "${WORK_DIR}/busybox" >"${WORK_DIR}/busybox_build.log" 2>&1; then
            BUSYBOX_BIN="${WORK_DIR}/busybox"
            log "compiled Lexell BusyBox from lexell/busybox/busybox.lxl"
        else
            echo "[lexos] WARN: Lexell BusyBox compile failed; falling back to prebuilt BusyBox" >&2
            tail -5 "${WORK_DIR}/busybox_build.log" >&2 || true
        fi
    fi
fi
if [ -z "${BUSYBOX_BIN}" ]; then
    BB_HOST="$(command -v busybox 2>/dev/null || true)"
    for cand in "${REPO_ROOT}/lexell/busybox/busybox" \
                "${MAIN_ROOT:+${MAIN_ROOT}/lexell/busybox/busybox}" \
                "${BB_HOST}" "${REPO_ROOT}/../ref/busybox-dl/busybox/busybox" \
                "${REPO_ROOT}/../ref/busybox-dl/busybox/_install/bin/busybox" \
                "${MAIN_ROOT:+${MAIN_ROOT}/../ref/busybox-dl/busybox/busybox}"; do
        if [ -n "${cand}" ] && [ -x "${cand}" ] && [ -f "${cand}" ]; then BUSYBOX_BIN="${cand}"; break; fi
    done
fi
if [ -n "${BUSYBOX_BIN}" ] && [ -x "${BUSYBOX_BIN}" ]; then
    cp -L "${BUSYBOX_BIN}" "${PART2_ROOT}/usr/bin/busybox"
    chmod 0755 "${PART2_ROOT}/usr/bin/busybox"
    ln "${PART2_ROOT}/usr/bin/busybox" "${PART2_ROOT}/bin/busybox"
    if [ "${BUSYBOX_BIN}" = "${WORK_DIR}/busybox" ]; then
        BUSYBOX_APPS="$("${WORK_DIR}/busybox" --list 2>/dev/null || true)"
    else
        BUSYBOX_APPS="$("${BUSYBOX_BIN}" --list 2>/dev/null || true)"
    fi
    BUSYBOX_LINKS=0
    if [ -n "${BUSYBOX_APPS}" ]; then
        while IFS= read -r app; do
            [ -n "${app}" ] || continue
            if [ ! -e "${PART2_ROOT}/bin/${app}" ] && [ ! -L "${PART2_ROOT}/bin/${app}" ]; then
                ln "${PART2_ROOT}/bin/busybox" "${PART2_ROOT}/bin/${app}"
                BUSYBOX_LINKS=$((BUSYBOX_LINKS + 1))
            fi
            if [ ! -e "${PART2_ROOT}/usr/bin/${app}" ] && [ ! -L "${PART2_ROOT}/usr/bin/${app}" ]; then
                ln "${PART2_ROOT}/bin/busybox" "${PART2_ROOT}/usr/bin/${app}"
                BUSYBOX_LINKS=$((BUSYBOX_LINKS + 1))
            fi
        done <<<"${BUSYBOX_APPS}"
        log "+ busybox ($(basename "${BUSYBOX_BIN}") -> /usr/bin/busybox, ${BUSYBOX_LINKS} hard-linked applets)"
    else
        echo "[lexos] WARN: BusyBox at ${BUSYBOX_BIN} --list failed; no applet links created" >&2
        skip_item "busybox-applets" "--list produced no applets"
    fi
else
    skip_item "busybox" "no Lexell BusyBox build, prebuilt BusyBox, or host busybox found"
fi

# Cross-link /bin to every /usr/bin entry (binaries are real in /usr/bin).
for f in "${PART2_ROOT}/usr/bin"/*; do
    [ -e "${f}" ] || continue
    nm="$(basename -- "${f}")"
    if [ ! -e "${PART2_ROOT}/bin/${nm}" ] && [ ! -L "${PART2_ROOT}/bin/${nm}" ]; then
        ln -s "../usr/bin/${nm}" "${PART2_ROOT}/bin/${nm}"
    fi
done

# Copy host dynamic-library dependencies for installed ELF executables (rootless).
if [ "${SKIP_DEPS:-0}" != "1" ]; then
    python3 - "${PART2_ROOT}" <<'PY' || true
import shutil, subprocess, sys
from pathlib import Path
root = Path(sys.argv[1])
seen = set(); copied = 0; missing = []
bindir = root / "usr/bin"
for p in sorted(bindir.iterdir()):
    if p.is_symlink() or not p.is_file():
        continue
    try:
        res = subprocess.run(["ldd", str(p)], capture_output=True, text=True, timeout=10)
    except Exception:
        continue
    out = res.stdout or ""
    err = res.stderr or ""
    if res.returncode != 0 and "not a dynamic executable" not in (out + err) and "statically linked" not in (out + err):
        continue
    for line in out.splitlines():
        line = line.strip()
        if not line or "linux-vdso" in line:
            continue
        if "not found" in line:
            missing.append(line)
            continue
        if "=>" in line:
            path_s = line.split("=>", 1)[1].strip().split(" (", 1)[0].strip()
        elif line.startswith("/"):
            path_s = line.split(" (", 1)[0].strip()
        else:
            continue
        if not path_s.startswith("/") or path_s in seen:
            continue
        src = Path(path_s)
        if not src.exists():
            continue
        seen.add(path_s)
        dst = root / path_s.lstrip("/")
        dst.parent.mkdir(parents=True, exist_ok=True)
        if not dst.exists():
            shutil.copy2(src.resolve(), dst)
            copied += 1
# Ensure the ELF interpreter path exists verbatim only if any dynamic binary was installed.
if seen:
    for interp in ("/lib64/ld-linux-x86-64.so.2", "/lib/ld-linux-x86-64.so.2", "/lib/ld-musl-x86_64.so.1"):
        src = Path(interp)
        if not src.exists():
            continue
        dst = root / interp.lstrip("/")
        if not dst.exists():
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src.resolve(), dst)
            copied += 1
if missing:
    print("[lexos] WARN: unresolved library deps: " + "; ".join(missing), file=sys.stderr)
print(f"[lexos] + dynamic libraries: {copied} copied ({len(seen)} dependencies seen, interpreter paths ensured)")
PY
fi

# USB boot identity: bind xhci_drv/lexfsd to partition 2 of THIS image only.
ROOT_PART_GUID=$(python3 -c 'import uuid; print(uuid.uuid4())')
ROOT_PART_GUID_RAW=$(python3 - "${ROOT_PART_GUID}" <<'PYGUID'
import sys, uuid
u = uuid.UUID(sys.argv[1])
b = u.bytes
raw = b[0:4][::-1] + b[4:6][::-1] + b[6:8][::-1] + b[8:16]
print(raw.hex())
PYGUID
)
printf 'part=2\nguid=%s\n' "${ROOT_PART_GUID_RAW}" > "${PART2_ROOT}/etc/usb_root_id"

# ---- ESP initrd (mod2): dynamic-loader closure for lexinit/apps ------------
if [ "${MODE}" = "auto" ]; then
    if [ -f "${PART2_ROOT}/usr/bin/lexui-host" ]; then RESOLVED_MODE="desktop"; else RESOLVED_MODE="server"; fi
else
    RESOLVED_MODE="${MODE}"
fi

log "generating initrd.tar (boot modules: lexinit.elf, xhci_drv, lexfsd.elf + config)"
python3 - "${ESP_ROOT}/boot/initrd.tar" "${PART2_ROOT}" "${ESP_ROOT}/boot/lexinit.elf" "${INITRD}" "${PART2_ROOT}/usr/bin/xhci_drv" "${ESP_ROOT}/boot/lexfsd.elf" "${PART2_ROOT}/etc/usb_root_id" "${RESOLVED_MODE}" "${DIAG_PAUSE}" <<'PYINITRD'
import io
import subprocess
import sys
import tarfile
from pathlib import Path

out_path = Path(sys.argv[1])
root = Path(sys.argv[2])
lexinit = Path(sys.argv[3])
user_tar = sys.argv[4] if len(sys.argv) > 4 else ""
xhci_src = sys.argv[5] if len(sys.argv) > 5 else ""
lexfsd_src = sys.argv[6] if len(sys.argv) > 6 else ""
rootid_src = sys.argv[7] if len(sys.argv) > 7 else ""

# Only inspect early-boot binaries that run before partition 2 is mounted.
# When lexinit.elf, xhci_drv, and lexfsd.elf are all static, initrd.tar carries
# zero .so files and zero ld-linux* symlinks.
targets = []
for cand in (lexinit, Path(xhci_src) if xhci_src else None, Path(lexfsd_src) if lexfsd_src else None):
    if cand is not None and cand.is_file():
        targets.append(cand)

deps = {}
missing = []
for p in targets:
    try:
        res = subprocess.run(["ldd", str(p)], capture_output=True, text=True, timeout=10)
    except Exception:
        continue
    out = res.stdout or ""
    err = res.stderr or ""
    if res.returncode != 0 and "not a dynamic executable" not in (out + err) and "statically linked" not in (out + err):
        continue
    for line in out.splitlines():
        line = line.strip()
        if not line or "linux-vdso" in line:
            continue
        if "not found" in line:
            missing.append(line)
            continue
        if "=>" in line:
            path_s = line.split("=>", 1)[1].strip().split(" (", 1)[0].strip()
        elif line.startswith("/"):
            path_s = line.split(" (", 1)[0].strip()
        else:
            continue
        if not path_s.startswith("/"):
            continue
        rel = path_s.lstrip("/")
        if rel.startswith("usr/lib64/"):
            rel = "usr/lib/" + rel[len("usr/lib64/"):]
        deps[rel] = path_s

if deps:
    ld_host = Path("/usr/lib/ld-linux-x86-64.so.2")
    if not ld_host.exists():
        ld_host = Path("/lib64/ld-linux-x86-64.so.2")
    if ld_host.exists():
        deps["usr/lib/ld-linux-x86-64.so.2"] = str(ld_host)

def add_bytes(tf: tarfile.TarFile, name: str, data: bytes, mode: int) -> None:
    ti = tarfile.TarInfo(name=name)
    ti.size = len(data)
    ti.mode = mode
    ti.uid = 0
    ti.gid = 0
    ti.uname = "root"
    ti.gname = "root"
    ti.mtime = 0
    tf.addfile(ti, io.BytesIO(data))

with tarfile.open(out_path, "w", format=tarfile.USTAR_FORMAT) as tf:
    for rel, src_s in sorted(deps.items()):
        src = Path(src_s)
        if not src.is_file():
            continue
        add_bytes(tf, rel, src.read_bytes(), 0o755)
    if "usr/lib/ld-linux-x86-64.so.2" in deps:
        ti = tarfile.TarInfo(name="lib64/ld-linux-x86-64.so.2")
        ti.type = tarfile.SYMTYPE
        ti.linkname = "/usr/lib/ld-linux-x86-64.so.2"
        ti.mode = 0o777
        ti.uid = 0
        ti.gid = 0
        ti.mtime = 0
        tf.addfile(ti)
    if user_tar and Path(user_tar).is_file():
        with tarfile.open(user_tar, "r:*") as uf:
            for m in uf.getmembers():
                name = m.name.lstrip("/")
                if not name:
                    continue
                if m.issym():
                    ti = tarfile.TarInfo(name=name)
                    ti.type = tarfile.SYMTYPE
                    ti.linkname = m.linkname
                    ti.mode = 0o777
                    ti.uid = 0
                    ti.gid = 0
                    ti.mtime = 0
                    tf.addfile(ti)
                elif m.isfile():
                    data = uf.extractfile(m).read()
                    add_bytes(tf, name, data, (m.mode & 0o777) or 0o755)
    if sys.argv[8] == "desktop":
        add_bytes(tf, "etc/desktop_input", b"1\n", 0o644)
    if sys.argv[9] == "1":
        add_bytes(tf, "etc/diag_pause", b"1\n", 0o644)
    for name, src_s, mode in (
        ("bin/xhci_drv", xhci_src, 0o755),
        ("bin/lexfsd", lexfsd_src, 0o755),
        ("etc/usb_root_id", rootid_src, 0o644),
    ):
        src = Path(src_s)
        if src_s and src.is_file():
            add_bytes(tf, name, src.read_bytes(), mode)

if missing:
    print("[lexos] WARN: initrd unresolved deps: " + "; ".join(missing), file=sys.stderr)
ld_note = " + /lib64/ld-linux symlink" if "usr/lib/ld-linux-x86-64.so.2" in deps else " (100% static, 0 .so)"
print(f"[lexos] + /boot/initrd.tar ({out_path.stat().st_size} bytes, {len(deps)} dependency files{ld_note}" + (", merged user initrd" if user_tar else "") + ")")
PYINITRD
HAS_INITRD=1

emit_limine_entry() {
    local title="$1" res="$2" init_cmd="$3"
    echo "/${title}"
    echo "    protocol: limine"
    if [ -n "${res}" ]; then echo "    resolution: ${res}"; fi
    echo "    path: boot():/boot/kernel.elf"
    echo "    module_path: boot():/boot/lexinit.elf"
    echo "    module_cmdline: ${init_cmd}"
    echo "    module_path: boot():/boot/lexfsd.elf"
    echo "    module_cmdline: lexfsd"
    if [ "${HAS_INITRD}" -eq 1 ]; then
        echo "    module_path: boot():/boot/initrd.tar"
        echo "    module_cmdline: initrd"
    fi
    if [ "${FBSIM}" -eq 1 ]; then
        echo "    module_path: boot():/boot/fbsim.bin"
        echo "    module_cmdline: fbsim"
    fi
    echo
}
{
    if [ "${DIAG_PAUSE}" = "1" ]; then
        echo "timeout: 15"
    else
        echo "timeout: 1"
    fi
    echo "serial: yes"
    echo
    if [ "${DIAG_PAUSE}" = "1" ]; then
        emit_limine_entry "LexOS Diagnostics (1920x1080)" "${RESOLUTION}" "lexinit desktop"
        emit_limine_entry "LexOS Diagnostics (native video)" "" "lexinit desktop"
        emit_limine_entry "LexOS Diagnostics (1024x768)" "1024x768x32" "lexinit desktop"
        emit_limine_entry "LexOS Headless Server" "${RESOLUTION}" "lexinit server"
    elif [ "${RESOLVED_MODE}" = "server" ]; then
        emit_limine_entry "LexOS Headless Server" "${RESOLUTION}" "lexinit server"
        emit_limine_entry "LexOS Desktop" "${RESOLUTION}" "lexinit desktop"
    else
        emit_limine_entry "LexOS Desktop" "${RESOLUTION}" "lexinit desktop"
        emit_limine_entry "LexOS Headless Server" "${RESOLUTION}" "lexinit server"
    fi
    emit_limine_entry "LexOS Recovery Shell" "" "lexinit recovery"
} > "${ESP_ROOT}/boot/limine.conf"

# ---- Rootfs: fonts ----------------------------------------------------------
FONT_PATH=""
copy_fonts_matching() {
    local pattern="$1" subdir="$2"
    local dest="${PART2_ROOT}/usr/share/fonts/${subdir}"
    local rel="/usr/share/fonts/${subdir}"
    local first="" n=0 f base
    while IFS= read -r f; do
        [ -z "${f}" ] && continue
        mkdir -p "${dest}"
        base="$(basename -- "${f}")"
        cp -L "${f}" "${dest}/${base}"
        [ -n "${first}" ] || first="${rel}/${base}"
        n=$((n + 1))
    done < <(find /usr/share/fonts /usr/local/share/fonts "${HOME}/.local/share/fonts" \
                -type f -iname "${pattern}" 2>/dev/null | sort || true)
    [ "${n}" -gt 0 ] || return 1
    for f in "${dest}"/*; do
        [ -f "${f}" ] || continue
        base="$(basename -- "${f}")"
        if [[ "${base}" == *Regular* ]]; then first="${rel}/${base}"; break; fi
    done
    FONT_PATH="${first}"
    log "+ /usr/share/fonts/${subdir} (${n} file(s), font=${FONT_PATH})"
    return 0
}
if ! copy_fonts_matching 'JetBrainsMono*.ttf' JetBrainsMono; then
    if ! copy_fonts_matching 'Inter*.ttf' Inter && ! copy_fonts_matching 'Inter*.otf' Inter; then
        if ! copy_fonts_matching 'DejaVuSans*.ttf' DejaVu; then
            if ! copy_fonts_matching 'LiberationSans-Regular.ttf' Liberation; then
                if ! copy_fonts_matching 'AdwaitaSans-Regular.ttf' Adwaita; then
                    skip_item "fonts" "no JetBrainsMono/Inter/DejaVu/Liberation/Adwaita font found"
                    FONT_PATH="/usr/share/fonts/DejaVu/DejaVuSans.ttf"
                fi
            fi
        fi
    fi
fi

# Ensure the lexterm_font built-in fallback paths resolve inside LexOS too.
if [ -n "${FONT_PATH}" ] && [ -f "${PART2_ROOT}${FONT_PATH}" ]; then
    mkdir -p "${PART2_ROOT}/usr/share/fonts/TTF"
    cp -f "${PART2_ROOT}${FONT_PATH}" "${PART2_ROOT}/usr/share/fonts/TTF/JetBrainsMonoNerdFont-Regular.ttf"
    cp -f "${PART2_ROOT}${FONT_PATH}" "${PART2_ROOT}/usr/share/fonts/TTF/DejaVuSansMono.ttf"
fi

# ---- Rootfs: curated LexDesk QOI wallpapers ---------------------------------
if [ -f "${SCRIPT_DIR}/gen_lexdesk_wallpapers.py" ]; then
    mkdir -p "${PART2_ROOT}/usr/share/lexdesk/backgrounds" "${PART2_ROOT}/usr/share/lexdesk/themes"
    python3 "${SCRIPT_DIR}/gen_lexdesk_wallpapers.py" \
        --out "${PART2_ROOT}/usr/share/lexdesk/backgrounds" \
        || die "gen_lexdesk_wallpapers.py failed"
    log "+ /usr/share/lexdesk/backgrounds ($(find "${PART2_ROOT}/usr/share/lexdesk/backgrounds" -type f -name '*.qoi' | wc -l) QOI wallpapers)"
fi

# ---- Rootfs: /etc, /home/lex, /var/lexcas -----------------------------------
cat > "${PART2_ROOT}/etc/lexos.yaml" <<EOF
# LexOS system configuration (consumed by lexinit and the desktop session)
hostname: lexos
mode: ${RESOLVED_MODE}
keymap: us
font: ${FONT_PATH}
font_size_px: 16
$(if [ "${MST_BUNDLED}" -eq 1 ]; then
    printf 'mst_kernel: /usr/lib/lexos/lpar/vmlinuz\n'
    printf 'mst_initrd: /usr/lib/lexos/lpar/initrd.cpio.gz\n'
    if [ -n "${MST_VFIO_BDF}" ]; then
        printf 'mst_vfio_bdf: "%s"\n' "${MST_VFIO_BDF}"
    fi
fi)
network:
  dhcp: true
services:
  - name: lexfsd
    critical: true
    cmd: /usr/bin/lexfsd
    respawn: true
    qos: critical
  - name: xhci_drv
    cmd: /usr/bin/xhci_drv
    pci_class: "0x0c0330"
    respawn: true
    qos: latency-sla
  - name: e1000e_drv
    cmd: /usr/bin/e1000e_drv
    pci_vendor_device: "0x8086:0x10d3"
    respawn: true
    qos: latency-sla
  - name: igc_drv
    cmd: /usr/bin/igc_drv
    pci_vendor_device: "0x8086:0x15f2"
    respawn: true
    qos: latency-sla
  - name: lexplex
    cmd: /usr/bin/lexplex
    respawn: true
    qos: critical
    enabled_in:
      - desktop
      - server
  - name: hda_drv
    cmd: /usr/bin/hda_drv
    pci_class: "0x040300"
    respawn: true
    qos: critical
    enabled_in:
      - desktop
  - name: lexaudio_oss
    cmd: /usr/bin/lexaudio_oss
    respawn: true
    qos: latency-sla
    enabled_in:
      - desktop
  - name: lexdesk
    cmd: $(if [ "${REQUIRE_LOGIN}" -eq 1 ]; then printf '/usr/bin/lexlogin --require-login'; else printf '/usr/bin/lexlogin --autologin %s' "${AUTOLOGIN_USER}"; fi)
    critical: true
    respawn: true
    qos: latency-sla
    enabled_in:
      - desktop
EOF

printf 'lexos\n' > "${PART2_ROOT}/etc/hostname"
cat > "${PART2_ROOT}/etc/passwd" <<'EOF'
root:x:0:0:root:/root:/bin/sh
lex:x:1000:1000:Lex:/mnt/home/lex:/bin/sh
guest:x:1001:1001:Guest:/mnt/home/guest:/bin/sh
EOF
cat > "${PART2_ROOT}/etc/group" <<'EOF'
root:x:0:
lex:x:1000:
guest:x:1001:
EOF
python3 - "${PART2_ROOT}/etc/shadow" "${USER_PASS}" <<'PYSHADOW'
import hashlib, os, sys
from pathlib import Path

out = Path(sys.argv[1])
user_pass = sys.argv[2]
iters = 10000

def mk_entry(user: str, password: str) -> str:
    salt = os.urandom(16)
    dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, iters, dklen=32)
    return f"{user}:$lexpbkdf2${iters}${salt.hex()}${dk.hex()}:19000:0:99999:7:::\n"

lines = [
    "root:!:19000:0:99999:7:::\n",
    mk_entry("lex", user_pass),
    mk_entry("guest", "guest"),
]
out.write_text("".join(lines), encoding="utf-8")
PYSHADOW
printf 'NAME="LexOS"\nID=lexos\nPRETTY_NAME="LexOS (LexellKernel + LexDesk)"\n' > "${PART2_ROOT}/etc/os-release"
printf '{"packages":[]}\n' > "${PART2_ROOT}/var/lexcas/installed.json"

cat > "${PART2_ROOT}/home/lex/welcome.txt" <<EOF
Welcome to LexOS!
Mode: ${RESOLVED_MODE}
Your desktop configuration is at ~/.config/lexdesk/config.yaml.
Packages live in /var/lexcas (use: lexpkg --bindir /usr/local/bin ...).
EOF
if [ -f "${KERNEL_POC}/userspace/hello_lexell.lxl" ]; then
    cp "${KERNEL_POC}/userspace/hello_lexell.lxl" "${PART2_ROOT}/home/lex/hello.lxl"
fi
cat > "${PART2_ROOT}/home/lex/.config/lexdesk/config.yaml" <<EOF
# LexDesk user configuration
theme: tokyo-night
mode: ${RESOLVED_MODE}
font: ${FONT_PATH}
fontSize: 16
shell: /bin/sh
EOF
cat > "${PART2_ROOT}/home/lex/.config/lexdesk/config.toml" <<'EOF'
# LexDesk appearance configuration
theme = "tokyo-night"
wallpaper = ""
corners = "sharp"
gaps = true
gaps_in = 5
gaps_out = 10
border_size = 2
bar_pos = "top"
bar_bg = "opaque"
window_opacity = "opaque"
animations = true
EOF
chmod 0644 "${PART2_ROOT}/etc/lexos.yaml" "${PART2_ROOT}/etc/usb_root_id" "${PART2_ROOT}/etc/hostname" \
    "${PART2_ROOT}/etc/passwd" "${PART2_ROOT}/etc/group" "${PART2_ROOT}/etc/os-release" \
    "${PART2_ROOT}/var/lexcas/installed.json" "${PART2_ROOT}/home/lex/welcome.txt" \
    "${PART2_ROOT}/home/lex/.config/lexdesk/config.yaml" \
    "${PART2_ROOT}/home/lex/.config/lexdesk/config.toml"

if [ -n "${ROOTFS_EXTRA}" ]; then
    cp -a "${ROOTFS_EXTRA}/." "${PART2_ROOT}/"
    log "overlay rootfs: ${ROOTFS_EXTRA}"
fi

find "${PART2_ROOT}" -type d -exec chmod 0755 {} +
chmod 1777 "${PART2_ROOT}/tmp"
chmod 0700 "${PART2_ROOT}/root" "${PART2_ROOT}/home/guest"
chmod 0750 "${PART2_ROOT}/home/lex"
find "${PART2_ROOT}/usr/bin" "${PART2_ROOT}/bin" -maxdepth 1 -type f -exec chmod 0755 {} +
find "${PART2_ROOT}/etc" "${PART2_ROOT}/home" "${PART2_ROOT}/usr/share" "${PART2_ROOT}/var/lexcas" \
    -type f -exec chmod 0644 {} + 2>/dev/null || true
chmod 0600 "${PART2_ROOT}/etc/shadow"

# ---- Build partitions and GPT image -----------------------------------------
PART1_MB=64
PART3_MB=16
PART2_MB=$((TOTAL_MB - PART1_MB - PART3_MB - 2))  # 1 MiB head + 1 MiB tail for GPT
[ "${PART2_MB}" -ge 64 ] || die "image too small for rootfs (${PART2_MB} MiB)"
PART1_START=2048
PART1_SECTORS=$((PART1_MB * 2048))
PART2_START=$((PART1_START + PART1_SECTORS))
PART2_SECTORS=$((PART2_MB * 2048))
PART3_START=$((PART2_START + PART2_SECTORS))
PART3_SECTORS=$((PART3_MB * 2048))

log "building ESP (${PART1_MB} MiB FAT32)"
python3 "${SCRIPT_DIR}/make_fat32_esp.py" "${WORK_DIR}/part1.img" "${PART1_MB}" "${ESP_ROOT}" "LEXOS ESP"
log "building rootfs (${PART2_MB} MiB ext4 4 KiB journaled)"
mke2fs -q -t ext4 -b 4096 -L LexOSRoot -d "${PART2_ROOT}" "${WORK_DIR}/part2.img" "${PART2_MB}M"
truncate -s "${PART2_MB}M" "${WORK_DIR}/part2.img"

# Rootless ext4 ownership & mode fixup by raw inode number (mke2fs -d copies build host UID/GID;
# using <ino> via `debugfs ls -p` guarantees symlinks are NEVER dereferenced).
python3 - "${WORK_DIR}/part2.img" "${WORK_DIR}/debugfs_chown.cmds" <<'PYCHOWN'
import re, subprocess, sys
from collections import deque
from pathlib import Path

img_path = sys.argv[1]
cmd_out = Path(sys.argv[2])

def ls_p(ino_num: int):
    r = subprocess.run(["debugfs", "-R", f"ls -p <{ino_num}>", img_path], capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(f"debugfs ls -p <{ino_num}> failed: {r.stderr}")
    bad = [ln for ln in r.stderr.splitlines() if ln.strip() and not re.match(r"^debugfs\s+\d", ln.strip())]
    if bad:
        raise SystemExit(f"debugfs ls -p <{ino_num}> stderr: {bad}")
    out = []
    for ln in r.stdout.splitlines():
        if not ln.startswith("/") or not ln.endswith("/"):
            continue
        parts = ln.split("/")
        if len(parts) < 8:
            continue
        ino = int(parts[1])
        mode = int(parts[2], 8)
        name = "/".join(parts[5:-2])
        out.append((ino, mode, name))
    return out

inode_owner: dict[int, tuple[int, int]] = {}
inode_mode: dict[int, str] = {}
visited_dirs: set[int] = set()
q = deque([("/", 2)])

while q:
    cur_path, cur_ino = q.popleft()
    if cur_ino in visited_dirs:
        continue
    visited_dirs.add(cur_ino)
    for ino, mode, name in ls_p(cur_ino):
        if name == "..":
            continue
        rel = cur_path if name == "." else (("/" + name) if cur_path == "/" else (cur_path + "/" + name))
        if rel == "/home/lex" or rel.startswith("/home/lex/"):
            uid, gid = 1000, 1000
        elif rel == "/home/guest" or rel.startswith("/home/guest/"):
            uid, gid = 1001, 1001
        else:
            uid, gid = 0, 0
        # If an inode is hardlinked both outside and inside /home/*, system ownership (0:0) wins.
        if ino not in inode_owner or (uid == 0 and gid == 0):
            inode_owner[ino] = (uid, gid)
        if rel == "/etc/shadow":
            inode_mode[ino] = "0100600"
        elif rel == "/root":
            inode_mode[ino] = "040700"
        elif rel == "/home/lex":
            inode_mode[ino] = "040750"
        elif rel == "/home/guest":
            inode_mode[ino] = "040700"
        elif rel == "/tmp":
            inode_mode[ino] = "041777"
        elif rel == "/lost+found":
            inode_mode[ino] = "040700"
        if name != "." and (mode & 0o170000) == 0o040000:
            q.append((rel, ino))

cmds = []
for ino in sorted(inode_owner):
    uid, gid = inode_owner[ino]
    cmds.append(f"sif <{ino}> uid {uid}")
    cmds.append(f"sif <{ino}> gid {gid}")
    if ino in inode_mode:
        cmds.append(f"sif <{ino}> mode {inode_mode[ino]}")

cmd_out.write_text("\n".join(cmds) + "\n", encoding="utf-8")
PYCHOWN
debugfs -w -f "${WORK_DIR}/debugfs_chown.cmds" "${WORK_DIR}/part2.img" >/dev/null 2>"${WORK_DIR}/debugfs_chown.err" \
    || { cat "${WORK_DIR}/debugfs_chown.err" >&2; die "debugfs ownership fixup failed"; }
python3 - "${WORK_DIR}/debugfs_chown.err" <<'PYCHKERR' || die "debugfs ownership fixup reported errors"
import re, sys
from pathlib import Path
lines = Path(sys.argv[1]).read_text(errors="replace").splitlines()
bad = [ln for ln in lines if ln.strip() and not re.match(r"^debugfs\s+\d", ln.strip())]
if bad:
    for b in bad:
        print(f"[lexos] debugfs error: {b}", file=sys.stderr)
    raise SystemExit(1)
PYCHKERR
log "building LEXCFG (${PART3_MB} MiB FAT32, GPT name LEXCFG)"
python3 "${SCRIPT_DIR}/make_fat32_esp.py" "${WORK_DIR}/part3.img" "${PART3_MB}" "${LEXCFG_ROOT}" allow-small "LEXCFG" \
    2>/dev/null

mkdir -p "$(dirname -- "${OUT_IMG}")"
truncate -s "${TOTAL_MB}M" "${OUT_IMG}"
sfdisk -q "${OUT_IMG}" <<EOF
label: gpt
start=${PART1_START}, size=${PART1_SECTORS}, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="EFI System"
start=${PART2_START}, size=${PART2_SECTORS}, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="LexOSRoot", uuid=${ROOT_PART_GUID}
start=${PART3_START}, size=${PART3_SECTORS}, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7, name="LEXCFG"
EOF
dd if="${WORK_DIR}/part1.img" of="${OUT_IMG}" bs=512 seek="${PART1_START}" conv=notrunc status=none
dd if="${WORK_DIR}/part2.img" of="${OUT_IMG}" bs=512 seek="${PART2_START}" conv=notrunc status=none
dd if="${WORK_DIR}/part3.img" of="${OUT_IMG}" bs=512 seek="${PART3_START}" conv=notrunc status=none

validate_image "${OUT_IMG}"

echo "[lexos] Built ${OUT_IMG} (${TOTAL_MB} MiB)"
echo "  sha256: $(sha256sum "${OUT_IMG}" | awk '{print $1}')"
echo "  mode: ${RESOLVED_MODE} (requested ${MODE}), resolution: ${RESOLUTION}"
echo "  kernel: ${KERNEL_SOURCE}"
echo "  lexinit: ${LEXINIT_SOURCE}"
echo "  lexfsd: ${LEXFSD_ELF:-userspace/lexfsd.c (musl-gcc -static)}"
echo "  fonts: ${FONT_PATH}"
if [ "${MST_BUNDLED}" -eq 1 ]; then
    echo "  mst_appliance: /usr/lib/lexos/lpar/{vmlinuz,initrd.cpio.gz}${MST_VFIO_BDF:+ (vfio_bdf=${MST_VFIO_BDF})}"
fi
if [ "${#SKIPPED[@]}" -gt 0 ]; then
    echo "  SKIPPED (${#SKIPPED[@]}): ${SKIPPED[*]}"
else
    echo "  SKIPPED: none"
fi
