#!/usr/bin/env bash
set -euo pipefail

# build_server_qcow2.sh -- Build a compressed headless LexOS Server qcow2 image.
#
# Wraps build_lexos_image.sh --mode server (default --size 512M) and converts
# the resulting raw UEFI/GPT image into a compressed qcow2 cloud image via
# `qemu-img convert -f raw -O qcow2 -c`.
#
# Usage:
#   scripts/build_server_qcow2.sh [options]
#
# Options:
#   --size SIZE              raw disk size passed to build_lexos_image.sh (default: 512M)
#   --out PATH               output qcow2 path (default: <kernel-poc>/build/lexos-server.qcow2)
#   --check                  validate an existing --out qcow2 image with qemu-img check/info
#   --kernel-elf PATH        reuse a built kernel.elf
#   --lexfsd-elf PATH        reuse a built lexfsd.elf
#   --lexinit-elf PATH       reuse a built lexinit.elf
#   --lexcfg-conffile PATH   content for the LEXCFG FAT partition config files
#   -h, --help               show this help

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
KERNEL_POC=$(cd -- "${SCRIPT_DIR}/.." && pwd)

SIZE="512M"
OUT_QCOW2="${KERNEL_POC}/build/lexos-server.qcow2"
CHECK_ONLY=0
KERNEL_ELF="${KERNEL_ELF:-}"
LEXFSD_ELF="${LEXFSD_ELF:-}"
LEXINIT_ELF="${LEXINIT_ELF:-}"
LEXCFG_CONFFILE=""

usage() { sed -n '4,21p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
log() { echo "[lexos-qcow2] $*"; }
die() { echo "[lexos-qcow2] ERROR: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --size) [ $# -ge 2 ] || die "--size needs a value"; SIZE="$2"; shift 2 ;;
        --size=*) SIZE="${1#*=}"; shift ;;
        --out) [ $# -ge 2 ] || die "--out needs a value"; OUT_QCOW2="$2"; shift 2 ;;
        --out=*) OUT_QCOW2="${1#*=}"; shift ;;
        --check) CHECK_ONLY=1; shift ;;
        --kernel-elf) [ $# -ge 2 ] || die "--kernel-elf needs a value"; KERNEL_ELF="$2"; shift 2 ;;
        --kernel-elf=*) KERNEL_ELF="${1#*=}"; shift ;;
        --lexfsd-elf) [ $# -ge 2 ] || die "--lexfsd-elf needs a value"; LEXFSD_ELF="$2"; shift 2 ;;
        --lexfsd-elf=*) LEXFSD_ELF="${1#*=}"; shift ;;
        --lexinit-elf) [ $# -ge 2 ] || die "--lexinit-elf needs a value"; LEXINIT_ELF="$2"; shift 2 ;;
        --lexinit-elf=*) LEXINIT_ELF="${1#*=}"; shift ;;
        --lexcfg-conffile) [ $# -ge 2 ] || die "--lexcfg-conffile needs a value"; LEXCFG_CONFFILE="$2"; shift 2 ;;
        --lexcfg-conffile=*) LEXCFG_CONFFILE="${1#*=}"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1 (try --help)" ;;
    esac
done

command -v qemu-img >/dev/null 2>&1 || die "qemu-img not found in PATH"

if [ "${CHECK_ONLY}" -eq 1 ]; then
    [ -f "${OUT_QCOW2}" ] || die "qcow2 image not found: ${OUT_QCOW2}"
    log "checking ${OUT_QCOW2}"
    qemu-img check "${OUT_QCOW2}"
    info="$(qemu-img info "${OUT_QCOW2}")"
    echo "${info}"
    grep -q '^file format: qcow2$' <<<"${info}" || die "${OUT_QCOW2} is not in qcow2 format"
    log "PASS: ${OUT_QCOW2} is a valid qcow2 image"
    exit 0
fi

WORK_DIR="$(mktemp -d -t lexos-qcow2-XXXXXX)"
cleanup() { rm -rf "${WORK_DIR}"; }
trap cleanup EXIT INT TERM

RAW_IMG="${WORK_DIR}/lexos-server.img"
BUILD_ARGS=(
    --mode server
    --size "${SIZE}"
    --out "${RAW_IMG}"
)
[ -n "${KERNEL_ELF}" ] && BUILD_ARGS+=(--kernel-elf "${KERNEL_ELF}")
[ -n "${LEXFSD_ELF}" ] && BUILD_ARGS+=(--lexfsd-elf "${LEXFSD_ELF}")
[ -n "${LEXINIT_ELF}" ] && BUILD_ARGS+=(--lexinit-elf "${LEXINIT_ELF}")
[ -n "${LEXCFG_CONFFILE}" ] && BUILD_ARGS+=(--lexcfg-conffile "${LEXCFG_CONFFILE}")

log "building raw headless server image (${SIZE})..."
bash "${SCRIPT_DIR}/build_lexos_image.sh" "${BUILD_ARGS[@]}"

mkdir -p "$(dirname -- "${OUT_QCOW2}")"
log "converting to compressed qcow2: ${OUT_QCOW2}"
qemu-img convert -f raw -O qcow2 -c "${RAW_IMG}" "${OUT_QCOW2}"
qemu-img check "${OUT_QCOW2}"
qemu-img info "${OUT_QCOW2}"
log "PASS: built ${OUT_QCOW2}"
