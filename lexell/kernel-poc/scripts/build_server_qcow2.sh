#!/usr/bin/env bash
set -euo pipefail

# build_server_qcow2.sh -- Build a headless LexOS Server disk image.
#
# Wraps build_lexos_image.sh --mode server (default --size 512M) and outputs
# a qcow2 cloud image (when qemu-img is installed), raw GPT image, or
# zstd-compressed raw GPT image.
#
# Usage:
#   scripts/build_server_qcow2.sh [options]
#
# Options:
#   --size SIZE              raw disk size passed to build_lexos_image.sh (default: 512M)
#   --format FORMAT          output format: auto|qcow2|raw|raw-zst (default: auto)
#   --out PATH               output image path (default depends on --format)
#   --check                  validate image with build_lexos_image.sh --check
#   --kernel-elf PATH        reuse a built kernel.elf
#   --lexfsd-elf PATH        reuse a built lexfsd.elf
#   --lexinit-elf PATH       reuse a built lexinit.elf
#   --lexcfg-conffile PATH   content for the LEXCFG FAT partition config files
#   -h, --help               show this help

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
KERNEL_POC=$(cd -- "${SCRIPT_DIR}/.." && pwd)

SIZE="512M"
FORMAT="auto"
OUT_PATH=""
CHECK_ONLY=0
KERNEL_ELF="${KERNEL_ELF:-}"
LEXFSD_ELF="${LEXFSD_ELF:-}"
LEXINIT_ELF="${LEXINIT_ELF:-}"
LEXCFG_CONFFILE=""

usage() { sed -n '4,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
log() { echo "[lexos-server] $*"; }
die() { echo "[lexos-server] ERROR: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --size) [ $# -ge 2 ] || die "--size needs a value"; SIZE="$2"; shift 2 ;;
        --size=*) SIZE="${1#*=}"; shift ;;
        --format) [ $# -ge 2 ] || die "--format needs a value"; FORMAT="$2"; shift 2 ;;
        --format=*) FORMAT="${1#*=}"; shift ;;
        --out) [ $# -ge 2 ] || die "--out needs a value"; OUT_PATH="$2"; shift 2 ;;
        --out=*) OUT_PATH="${1#*=}"; shift ;;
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

case "${FORMAT}" in
    auto)
        if command -v qemu-img >/dev/null 2>&1; then
            RESOLVED_FORMAT="qcow2"
        else
            RESOLVED_FORMAT="raw"
            log "INFO: qemu-img not found; defaulting --format auto to raw"
        fi
        ;;
    qcow2|raw|raw-zst)
        RESOLVED_FORMAT="${FORMAT}"
        ;;
    *)
        die "invalid --format '${FORMAT}' (expected auto|qcow2|raw|raw-zst)"
        ;;
esac

if [ -z "${OUT_PATH}" ]; then
    case "${RESOLVED_FORMAT}" in
        qcow2) OUT_PATH="${KERNEL_POC}/build/lexos-server.qcow2" ;;
        raw) OUT_PATH="${KERNEL_POC}/build/lexos-server.img" ;;
        raw-zst) OUT_PATH="${KERNEL_POC}/build/lexos-server.img.zst" ;;
    esac
fi

if [ "${RESOLVED_FORMAT}" = "qcow2" ]; then
    command -v qemu-img >/dev/null 2>&1 || die "qemu-img not found in PATH (use --format raw or --format raw-zst)"
fi
if [ "${RESOLVED_FORMAT}" = "raw-zst" ]; then
    command -v zstd >/dev/null 2>&1 || die "zstd not found in PATH (required for --format raw-zst)"
fi

WORK_DIR="$(mktemp -d -t lexos-server-XXXXXX)"
cleanup() { rm -rf "${WORK_DIR}"; }
trap cleanup EXIT INT TERM

if [ "${CHECK_ONLY}" -eq 1 ]; then
    [ -f "${OUT_PATH}" ] || die "image not found: ${OUT_PATH}"
    log "checking ${OUT_PATH} (format=${RESOLVED_FORMAT})"
    case "${RESOLVED_FORMAT}" in
        qcow2)
            qemu-img check "${OUT_PATH}"
            info="$(qemu-img info "${OUT_PATH}")"
            echo "${info}"
            grep -q '^file format: qcow2$' <<<"${info}" || die "${OUT_PATH} is not in qcow2 format"
            tmp_raw="${WORK_DIR}/check.img"
            qemu-img convert -f qcow2 -O raw "${OUT_PATH}" "${tmp_raw}"
            bash "${SCRIPT_DIR}/build_lexos_image.sh" --check --out "${tmp_raw}"
            ;;
        raw)
            bash "${SCRIPT_DIR}/build_lexos_image.sh" --check --out "${OUT_PATH}"
            ;;
        raw-zst)
            tmp_raw="${WORK_DIR}/check.img"
            zstd -dq -f "${OUT_PATH}" -o "${tmp_raw}"
            bash "${SCRIPT_DIR}/build_lexos_image.sh" --check --out "${tmp_raw}"
            ;;
    esac
    log "PASS: ${OUT_PATH} is a valid ${RESOLVED_FORMAT} server image"
    exit 0
fi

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

mkdir -p "$(dirname -- "${OUT_PATH}")"
case "${RESOLVED_FORMAT}" in
    qcow2)
        log "converting to compressed qcow2: ${OUT_PATH}"
        qemu-img convert -f raw -O qcow2 -c "${RAW_IMG}" "${OUT_PATH}"
        qemu-img check "${OUT_PATH}"
        qemu-img info "${OUT_PATH}"
        ;;
    raw)
        log "writing raw GPT image: ${OUT_PATH}"
        mv -f "${RAW_IMG}" "${OUT_PATH}"
        ;;
    raw-zst)
        log "compressing raw GPT image with zstd: ${OUT_PATH}"
        zstd -q -T0 -10 -f "${RAW_IMG}" -o "${OUT_PATH}"
        ;;
esac
log "PASS: built ${OUT_PATH} (format=${RESOLVED_FORMAT})"
