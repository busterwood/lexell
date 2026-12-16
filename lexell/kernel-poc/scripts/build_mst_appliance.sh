#!/usr/bin/env bash
set -euo pipefail

# build_mst_appliance.sh -- Build reproducible in-repo DP 1.4 MST LexLPAR
# appliance artifacts (mst-initrd.cpio.gz and optional mst-vmlinuz).
#
# Usage:
#   scripts/build_mst_appliance.sh [options]
#
# Options:
#   --out-dir DIR          output directory (default <kernel-poc>/build/mst-appliance)
#   --kernel-src DIR       path to unpacked Linux kernel source tree
#   --linux-version VER    pinned Linux version for --download (default 6.12.22)
#   --download             download Linux tarball into --cache-dir if not cached
#   --sha256 HEX           expected SHA-256 of downloaded Linux tarball
#   --cache-dir DIR        tarball/unpack cache directory (default <kernel-poc>/build/mst-cache)
#   --initrd-only          build only deterministic mst-initrd.cpio.gz + manifest.sha256
#   --firmware-dir DIR     amdgpu firmware directory (default /lib/firmware/amdgpu)
#   --no-firmware          do not bundle amdgpu firmware blobs into initramfs
#   --check                validate existing artifacts in --out-dir and exit
#   -h, --help             show this help

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
KERNEL_POC=$(cd -- "${SCRIPT_DIR}/.." && pwd)
CONFIG_FRAG="${KERNEL_POC}/configs/mst_amdgpu.config"
MODESET_SRC="${KERNEL_POC}/userspace/modeset_helper.c"
MUSL_GCC="${MUSL_GCC:-musl-gcc}"

OUT_DIR="${KERNEL_POC}/build/mst-appliance"
KERNEL_SRC=""
LINUX_VERSION="6.12.22"
DO_DOWNLOAD=0
TARBALL_SHA256=""
CACHE_DIR="${KERNEL_POC}/build/mst-cache"
INITRD_ONLY=0
FIRMWARE_DIR="/lib/firmware/amdgpu"
FIRMWARE_DIR_EXPLICIT=0
NO_FIRMWARE=0
CHECK_ONLY=0

usage() { sed -n '4,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
log() { echo "[mst-appliance] $*"; }
die() { echo "[mst-appliance] ERROR: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --out-dir) [ $# -ge 2 ] || die "--out-dir needs a value"; OUT_DIR="$2"; shift 2 ;;
        --out-dir=*) OUT_DIR="${1#*=}"; shift ;;
        --kernel-src) [ $# -ge 2 ] || die "--kernel-src needs a value"; KERNEL_SRC="$2"; shift 2 ;;
        --kernel-src=*) KERNEL_SRC="${1#*=}"; shift ;;
        --linux-version) [ $# -ge 2 ] || die "--linux-version needs a value"; LINUX_VERSION="$2"; shift 2 ;;
        --linux-version=*) LINUX_VERSION="${1#*=}"; shift ;;
        --download) DO_DOWNLOAD=1; shift ;;
        --sha256) [ $# -ge 2 ] || die "--sha256 needs a value"; TARBALL_SHA256="$2"; shift 2 ;;
        --sha256=*) TARBALL_SHA256="${1#*=}"; shift ;;
        --cache-dir) [ $# -ge 2 ] || die "--cache-dir needs a value"; CACHE_DIR="$2"; shift 2 ;;
        --cache-dir=*) CACHE_DIR="${1#*=}"; shift ;;
        --initrd-only) INITRD_ONLY=1; shift ;;
        --firmware-dir)
            [ $# -ge 2 ] || die "--firmware-dir needs a value"
            FIRMWARE_DIR="$2"; FIRMWARE_DIR_EXPLICIT=1; shift 2 ;;
        --firmware-dir=*)
            FIRMWARE_DIR="${1#*=}"; FIRMWARE_DIR_EXPLICIT=1; shift ;;
        --no-firmware) NO_FIRMWARE=1; shift ;;
        --check) CHECK_ONLY=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1 (try --help)" ;;
    esac
done

validate_artifacts() {
    local dir="$1"
    [ -d "${dir}" ] || die "artifact directory not found: ${dir}"
    [ -f "${dir}/manifest.sha256" ] || die "missing ${dir}/manifest.sha256"
    [ -f "${dir}/mst-initrd.cpio.gz" ] || die "missing ${dir}/mst-initrd.cpio.gz"

    (cd "${dir}" && sha256sum -c --quiet manifest.sha256) \
        || die "sha256sum -c manifest.sha256 failed in ${dir}"

    python3 - "${dir}/mst-initrd.cpio.gz" "${dir}/mst-vmlinuz" <<'PYCHECK'
import gzip, struct, sys
from pathlib import Path

initrd_path = Path(sys.argv[1])
vmlinuz_path = Path(sys.argv[2])

raw = gzip.decompress(initrd_path.read_bytes())

pos = 0
entries = {}
while pos + 110 <= len(raw):
    magic = raw[pos:pos + 6]
    if magic != b"070701":
        raise SystemExit(f"bad cpio magic {magic!r} at offset {pos}")
    filesize = int(raw[pos + 54:pos + 62], 16)
    namesize = int(raw[pos + 94:pos + 102], 16)
    mode = int(raw[pos + 14:pos + 22], 16)
    name_start = pos + 110
    name_end = name_start + namesize
    name = raw[name_start:name_end].rstrip(b"\x00").decode("utf-8")
    data_start = (name_end + 3) & ~3
    data_end = data_start + filesize
    if name_end > len(raw) or data_end > len(raw):
        raise SystemExit(f"truncated cpio entry {name!r} (data_end={data_end} > {len(raw)})")
    if name == "TRAILER!!!":
        break
    entries[name] = (mode, raw[data_start:data_end])
    pos = (data_end + 3) & ~3
else:
    raise SystemExit("cpio archive missing TRAILER!!!")

for req in ("dev", "proc", "sys", "init"):
    if req not in entries:
        raise SystemExit(f"mst-initrd.cpio.gz missing required entry: {req}")

init_mode, init_data = entries["init"]
if (init_mode & 0o111) == 0:
    raise SystemExit(f"/init is not executable (mode={oct(init_mode)})")
if len(init_data) < 64 or init_data[:4] != b"\x7fELF" or init_data[4] != 2:
    raise SystemExit("/init is not an ELF64 executable")
e_machine, = struct.unpack_from("<H", init_data, 18)
if e_machine != 62:
    raise SystemExit(f"/init e_machine={e_machine}, expected 62 (x86_64)")
phoff, = struct.unpack_from("<Q", init_data, 32)
phentsize, phnum = struct.unpack_from("<HH", init_data, 54)
for i in range(phnum):
    ptype, = struct.unpack_from("<I", init_data, phoff + i * phentsize)
    if ptype == 3:
        raise SystemExit("/init has PT_INTERP (must be statically linked)")

fw_files = [k for k in entries if k.startswith("lib/firmware/amdgpu/") and (entries[k][0] & 0o170000) == 0o100000]
print(f"[mst-appliance] check OK: mst-initrd.cpio.gz ({initrd_path.stat().st_size} bytes, "
      f"/init={len(init_data)} bytes static x86_64 ELF, {len(fw_files)} firmware blob(s))")

if vmlinuz_path.exists():
    kdata = vmlinuz_path.read_bytes()
    if len(kdata) < 0x268 or kdata[0x1fe:0x200] != b"\x55\xaa" or kdata[0x202:0x206] != b"HdrS":
        raise SystemExit(f"{vmlinuz_path} is not a valid Linux x86_64 bzImage")
    proto, = struct.unpack_from("<H", kdata, 0x206)
    print(f"[mst-appliance] check OK: mst-vmlinuz ({len(kdata)} bytes, Linux boot proto 0x{proto:04x})")
PYCHECK
}

if [ "${CHECK_ONLY}" -eq 1 ]; then
    validate_artifacts "${OUT_DIR}"
    exit 0
fi

if [[ ! "${LINUX_VERSION}" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?(-rc[0-9]+)?$ ]]; then
    die "invalid --linux-version '${LINUX_VERSION}' (expected e.g. 6.12.22 or 6.13-rc1)"
fi

command -v "${MUSL_GCC}" >/dev/null 2>&1 || die "musl-gcc not found (set MUSL_GCC)"
command -v python3 >/dev/null 2>&1 || die "python3 not found"
[ -f "${MODESET_SRC}" ] || die "missing ${MODESET_SRC}"
[ -f "${CONFIG_FRAG}" ] || die "missing ${CONFIG_FRAG}"

# Early kbuild tool check when building the Linux kernel bzImage.
if [ "${INITRD_ONLY}" -eq 0 ]; then
    MISSING_TOOLS=()
    for tool in make gcc flex bison bc perl; do
        if ! command -v "${tool}" >/dev/null 2>&1; then
            MISSING_TOOLS+=("${tool}")
        fi
    done
    if [ ! -f /usr/include/openssl/bio.h ] && ! (command -v pkg-config >/dev/null 2>&1 && pkg-config --exists libcrypto); then
        MISSING_TOOLS+=("openssl-headers")
    fi
    if [ "${#MISSING_TOOLS[@]}" -gt 0 ]; then
        die "missing Linux kbuild prerequisites: ${MISSING_TOOLS[*]}. Install them (e.g. pacman -S ${MISSING_TOOLS[*]} / apt install ${MISSING_TOOLS[*]}) or pass --initrd-only."
    fi
    if [ -z "${KERNEL_SRC}" ] && [ "${DO_DOWNLOAD}" -eq 0 ]; then
        die "kernel build requested without --kernel-src DIR or --download (or pass --initrd-only)"
    fi
fi

WORK_DIR="$(mktemp -d -t mst-appliance-XXXXXX)"
cleanup() { rm -rf "${WORK_DIR}"; }
trap cleanup EXIT INT TERM

mkdir -p "${OUT_DIR}"

# ---- Step 1: Build deterministic static /init (modeset_helper) --------------
log "compiling static modeset_helper with ${MUSL_GCC} -static -Os"
"${MUSL_GCC}" -static -Os -g0 -Wall -Wextra -Werror \
    -Wl,--build-id=none -frandom-seed=modeset_helper \
    -I"${KERNEL_POC}/userspace" \
    "${MODESET_SRC}" \
    -o "${WORK_DIR}/init"
chmod 0755 "${WORK_DIR}/init"

# ---- Step 2: Stage deterministic initramfs + pack newc cpio + gzip -n -9 ----
INITRD_OUT="${OUT_DIR}/mst-initrd.cpio.gz"
python3 - "${WORK_DIR}/init" "${INITRD_OUT}" "${NO_FIRMWARE}" "${FIRMWARE_DIR}" "${FIRMWARE_DIR_EXPLICIT}" <<'PYPACK'
import fnmatch
import gzip
import os
import sys
from pathlib import Path

init_bin = Path(sys.argv[1])
out_path = Path(sys.argv[2])
no_fw = sys.argv[3] == "1"
fw_dir = Path(sys.argv[4])
fw_explicit = sys.argv[5] == "1"

# Minimal Radeon 780M / Phoenix / DCN 3.1.4 firmware set when using host /lib/firmware/amdgpu.
DEFAULT_780M_PATTERNS = (
    "dcn_3_1_4_*.bin*",
    "gc_11_0_1_*.bin*",
    "psp_13_0_4_*.bin*",
    "sdma_6_0_1*.bin*",
    "vcn_4_0_2*.bin*",
    "mes_11_0*.bin*",
)

entries: list[tuple[str, int, bytes]] = [
    ("dev",  0o040755, b""),
    ("proc", 0o040755, b""),
    ("sys",  0o040755, b""),
    ("init", 0o100755, init_bin.read_bytes()),
]

fw_files: list[Path] = []
if not no_fw:
    if fw_dir.is_dir():
        for p in sorted(fw_dir.iterdir(), key=lambda x: x.name):
            if not p.is_file():
                continue
            if fw_explicit:
                if ".bin" in p.name:
                    fw_files.append(p)
            else:
                if any(fnmatch.fnmatch(p.name, pat) for pat in DEFAULT_780M_PATTERNS):
                    fw_files.append(p)
    elif fw_explicit:
        raise SystemExit(f"[mst-appliance] ERROR: --firmware-dir not found: {fw_dir}")

if fw_files:
    entries.extend([
        ("lib", 0o040755, b""),
        ("lib/firmware", 0o040755, b""),
        ("lib/firmware/amdgpu", 0o040755, b""),
    ])
    for p in fw_files:
        entries.append((f"lib/firmware/amdgpu/{p.name}", 0o100644, p.read_bytes()))

# Deterministic ordering: sort by path while preserving parent directory creation order.
entries.sort(key=lambda item: item[0])

def pad4(buf: bytearray) -> None:
    rem = len(buf) & 3
    if rem:
        buf.extend(b"\x00" * (4 - rem))

cpio_buf = bytearray()
ino = 1
for name, mode, data in entries:
    is_dir = (mode & 0o170000) == 0o040000
    nlink = 2 if is_dir else 1
    name_b = name.encode("utf-8") + b"\x00"
    hdr = (
        f"070701"
        f"{ino:08x}"
        f"{mode:08x}"
        f"{0:08x}"
        f"{0:08x}"
        f"{nlink:08x}"
        f"{0:08x}"
        f"{len(data):08x}"
        f"{0:08x}"
        f"{0:08x}"
        f"{0:08x}"
        f"{0:08x}"
        f"{len(name_b):08x}"
        f"{0:08x}"
    ).encode("ascii")
    cpio_buf.extend(hdr)
    cpio_buf.extend(name_b)
    pad4(cpio_buf)
    if data:
        cpio_buf.extend(data)
        pad4(cpio_buf)
    ino += 1

trailer_name = b"TRAILER!!!\x00"
trailer_hdr = (
    f"070701"
    f"{0:08x}{0:08x}{0:08x}{0:08x}"
    f"{1:08x}{0:08x}{0:08x}{0:08x}{0:08x}{0:08x}{0:08x}"
    f"{len(trailer_name):08x}{0:08x}"
).encode("ascii")
cpio_buf.extend(trailer_hdr)
cpio_buf.extend(trailer_name)
pad4(cpio_buf)
rem512 = len(cpio_buf) % 512
if rem512:
    cpio_buf.extend(b"\x00" * (512 - rem512))

with open(out_path, "wb") as raw_f:
    with gzip.GzipFile(filename="", mode="wb", fileobj=raw_f, compresslevel=9, mtime=0) as gz:
        gz.write(cpio_buf)

print(f"[mst-appliance] built {out_path} ({out_path.stat().st_size} bytes, "
      f"{len(entries)} entries, {len(fw_files)} firmware blob(s))")
PYPACK

# ---- Step 3: Optional Linux bzImage build -----------------------------------
VMLINUZ_OUT="${OUT_DIR}/mst-vmlinuz"
BUILT_VMLINUZ=0
if [ "${INITRD_ONLY}" -eq 0 ]; then
    if [ -z "${KERNEL_SRC}" ] && [ "${DO_DOWNLOAD}" -eq 1 ]; then
        mkdir -p "${CACHE_DIR}"
        MAJOR="${LINUX_VERSION%%.*}"
        TARBALL="${CACHE_DIR}/linux-${LINUX_VERSION}.tar.xz"
        URL="https://cdn.kernel.org/pub/linux/kernel/v${MAJOR}.x/linux-${LINUX_VERSION}.tar.xz"
        if [ ! -f "${TARBALL}" ]; then
            log "downloading ${URL}"
            command -v curl >/dev/null 2>&1 || die "curl required for --download"
            curl -fL --retry 3 -o "${TARBALL}.tmp" "${URL}"
            mv "${TARBALL}.tmp" "${TARBALL}"
        fi
        if [ -n "${TARBALL_SHA256}" ]; then
            ACTUAL_SHA="$(sha256sum "${TARBALL}" | awk '{print $1}')"
            if [ "${ACTUAL_SHA}" != "${TARBALL_SHA256}" ]; then
                die "tarball SHA-256 mismatch: expected ${TARBALL_SHA256}, got ${ACTUAL_SHA}"
            fi
            log "verified tarball SHA-256 ${ACTUAL_SHA}"
        else
            echo "[mst-appliance] WARN: --download used without --sha256; skipping tarball integrity check" >&2
        fi
        KERNEL_SRC="${CACHE_DIR}/linux-${LINUX_VERSION}"
        if [ ! -d "${KERNEL_SRC}" ]; then
            log "extracting ${TARBALL} into ${CACHE_DIR}"
            tar -C "${CACHE_DIR}" -xf "${TARBALL}"
        fi
    fi

    [ -d "${KERNEL_SRC}" ] || die "kernel source directory not found: ${KERNEL_SRC}"
    [ -f "${KERNEL_SRC}/Makefile" ] || die "invalid kernel source (missing Makefile): ${KERNEL_SRC}"
    [ -x "${KERNEL_SRC}/scripts/kconfig/merge_config.sh" ] || [ -f "${KERNEL_SRC}/scripts/kconfig/merge_config.sh" ] \
        || die "kernel source missing scripts/kconfig/merge_config.sh"

    KBUILD_OUT="${WORK_DIR}/kbuild"
    mkdir -p "${KBUILD_OUT}"
    log "configuring minimal MST amdgpu kernel from ${KERNEL_SRC}"
    make -C "${KERNEL_SRC}" O="${KBUILD_OUT}" ARCH=x86_64 allnoconfig
    bash "${KERNEL_SRC}/scripts/kconfig/merge_config.sh" -m -O "${KBUILD_OUT}" \
        "${KBUILD_OUT}/.config" "${CONFIG_FRAG}"
    make -C "${KERNEL_SRC}" O="${KBUILD_OUT}" ARCH=x86_64 olddefconfig
    log "building bzImage with $(nproc) jobs"
    make -C "${KERNEL_SRC}" O="${KBUILD_OUT}" ARCH=x86_64 -j"$(nproc)" bzImage
    cp "${KBUILD_OUT}/arch/x86/boot/bzImage" "${VMLINUZ_OUT}"
    chmod 0644 "${VMLINUZ_OUT}"
    BUILT_VMLINUZ=1
    log "built ${VMLINUZ_OUT} ($(stat -c%s "${VMLINUZ_OUT}") bytes)"
fi

# ---- Step 4: Write manifest.sha256 ------------------------------------------
MANIFEST="${OUT_DIR}/manifest.sha256"
{
    echo "# LexLPAR DP 1.4 MST appliance manifest"
    echo "# size=$(stat -c%s "${INITRD_OUT}") file=mst-initrd.cpio.gz"
    if [ "${BUILT_VMLINUZ}" -eq 1 ] && [ -f "${VMLINUZ_OUT}" ]; then
        echo "# size=$(stat -c%s "${VMLINUZ_OUT}") file=mst-vmlinuz"
    fi
    (cd "${OUT_DIR}" && sha256sum mst-initrd.cpio.gz)
    if [ "${BUILT_VMLINUZ}" -eq 1 ] && [ -f "${VMLINUZ_OUT}" ]; then
        (cd "${OUT_DIR}" && sha256sum mst-vmlinuz)
    fi
} > "${MANIFEST}"
chmod 0644 "${MANIFEST}"

validate_artifacts "${OUT_DIR}"
log "manifest written to ${MANIFEST}"
