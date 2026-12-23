#!/usr/bin/env bash
set -euo pipefail

# run_stage1_dogfood.sh -- Boot a LexOS Stage 1 Headless Server UEFI/GPT image
# under OVMF + QEMU/KVM with host-forwarded HTTP, LexMail, and PostgreSQL ports.
#
# Usage:
#   scripts/run_stage1_dogfood.sh [options]
#
# Options:
#   --image PATH        Stage 1 GPT disk image (default: /tmp/lexos-stage1-dogfood.img)
#   --cpus N            vCPU count (default: 4)
#   --mem SIZE          guest RAM size (default: 1024M)
#   --http-port P       host port forwarded to guest :8080 (default: 8080)
#   --mail-port P       host port forwarded to guest :8480 (default: 8480)
#   --pg-port P         host port forwarded to guest :5432 (default: 5432)
#   --monitor PATH      QEMU monitor Unix socket path (default: /tmp/lexos-stage1.mon)
#   -h, --help          show this help

IMAGE="/tmp/lexos-stage1-dogfood.img"
CPUS="4"
MEM="1024M"
HTTP_PORT="8080"
MAIL_PORT="8480"
PG_PORT="5432"
MON_SOCK="/tmp/lexos-stage1.mon"

usage() { sed -n '4,18p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
die() { echo "[run-stage1] ERROR: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --image) [ $# -ge 2 ] || die "--image needs a value"; IMAGE="$2"; shift 2 ;;
        --image=*) IMAGE="${1#*=}"; shift ;;
        --cpus) [ $# -ge 2 ] || die "--cpus needs a value"; CPUS="$2"; shift 2 ;;
        --cpus=*) CPUS="${1#*=}"; shift ;;
        --mem) [ $# -ge 2 ] || die "--mem needs a value"; MEM="$2"; shift 2 ;;
        --mem=*) MEM="${1#*=}"; shift ;;
        --http-port) [ $# -ge 2 ] || die "--http-port needs a value"; HTTP_PORT="$2"; shift 2 ;;
        --http-port=*) HTTP_PORT="${1#*=}"; shift ;;
        --mail-port) [ $# -ge 2 ] || die "--mail-port needs a value"; MAIL_PORT="$2"; shift 2 ;;
        --mail-port=*) MAIL_PORT="${1#*=}"; shift ;;
        --pg-port) [ $# -ge 2 ] || die "--pg-port needs a value"; PG_PORT="$2"; shift 2 ;;
        --pg-port=*) PG_PORT="${1#*=}"; shift ;;
        --monitor) [ $# -ge 2 ] || die "--monitor needs a value"; MON_SOCK="$2"; shift 2 ;;
        --monitor=*) MON_SOCK="${1#*=}"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1 (try --help)" ;;
    esac
done

[ -f "${IMAGE}" ] || die "disk image not found: ${IMAGE}"
command -v qemu-system-x86_64 >/dev/null 2>&1 || die "qemu-system-x86_64 not found in PATH"

OVMF_CODE=""
OVMF_VARS=""
for d in /usr/share/edk2/x64 /usr/share/OVMF/x64 /usr/share/edk2-ovmf/x64 /usr/share/qemu; do
    if [ -f "${d}/OVMF_CODE.4m.fd" ] && [ -f "${d}/OVMF_VARS.4m.fd" ]; then
        OVMF_CODE="${d}/OVMF_CODE.4m.fd"
        OVMF_VARS="${d}/OVMF_VARS.4m.fd"
        break
    fi
done
[ -n "${OVMF_CODE}" ] || die "OVMF_CODE.4m.fd / OVMF_VARS.4m.fd not found"

WORK_DIR="$(mktemp -d -t lexos-stage1-run-XXXXXX)"
cleanup() { rm -rf "${WORK_DIR}"; }
trap cleanup EXIT INT TERM

VARS_COPY="${WORK_DIR}/OVMF_VARS.4m.fd"
cp "${OVMF_VARS}" "${VARS_COPY}"
rm -f "${MON_SOCK}"

echo "[run-stage1] image=${IMAGE} cpus=${CPUS} mem=${MEM}"
echo "[run-stage1] forward: http://127.0.0.1:${HTTP_PORT} -> :8080, mail://127.0.0.1:${MAIL_PORT} -> :8480, pg://127.0.0.1:${PG_PORT} -> :5432"
echo "[run-stage1] monitor: ${MON_SOCK}"

qemu-system-x86_64 \
    -machine q35,accel=kvm \
    -enable-kvm \
    -cpu host \
    -smp "${CPUS}" \
    -m "${MEM}" \
    -drive if=pflash,format=raw,readonly=on,file="${OVMF_CODE}" \
    -drive if=pflash,format=raw,file="${VARS_COPY}" \
    -drive file="${IMAGE}",format=raw,if=none,id=disk0,cache=none,aio=threads \
    -device virtio-blk-pci,drive=disk0,bootindex=1 \
    -netdev "user,id=net0,dhcpstart=10.0.2.20,hostfwd=tcp:127.0.0.1:${HTTP_PORT}-:8080,hostfwd=tcp:127.0.0.1:${MAIL_PORT}-:8480,hostfwd=tcp:127.0.0.1:${PG_PORT}-:5432" \
    -device virtio-net-pci,netdev=net0 \
    -monitor "unix:${MON_SOCK},server,nowait" \
    -nographic
