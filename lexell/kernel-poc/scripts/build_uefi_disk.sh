#!/usr/bin/env bash
set -euo pipefail

# Rootless Pure-64-bit UEFI GPT Disk Image Builder for LexellKernel
# Produces a configurable GPT image (default 82 MiB, or DISK_MB=... for multi-GiB ext4):
#   Partition 1: 34 MiB FAT32 ESP (LBA 2048..71679) -> Limine BOOTX64.EFI + kernel.elf + lexinit.elf
#   Partition 2: ext2/ext4 rootfs (LBA 71680..) -> persistent /bin, /etc, /home
#   Partition 3 (optional, when LEXCFG_CONF=...): 4 MiB LEXCFG config partition
#
# Usage: DISK_MB=2048 PART2_FSTYPE=ext4 LEXCFG_CONF=node.conf bash scripts/build_uefi_disk.sh [output.img]

OUT_IMG="${1:-lexell-os.img}"
DISK_MB="${DISK_MB:-82}"
PART2_FSTYPE="${PART2_FSTYPE:-ext2}"
LEXCFG_CONF="${LEXCFG_CONF:-}"

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
KERNEL_POC=$(cd -- "${SCRIPT_DIR}/.." && pwd)
REPO_ROOT=$(cd -- "${KERNEL_POC}/../.." && pwd)

export LXL_LIB="${LXL_LIB:-${REPO_ROOT}/lexell/lib}"
LEXELLC="${LEXELLC:-${REPO_ROOT}/lexell/compiler/out/lxlc}"
AS="${AS:-as}"
LD="${LD:-ld}"
MUSL_GCC="${MUSL_GCC:-musl-gcc}"
LIMINE_EFI="${LIMINE_EFI:-/usr/share/limine/BOOTX64.EFI}"

if [ ! -f "${LIMINE_EFI}" ]; then
    echo "ERROR: Missing Limine UEFI bootloader at ${LIMINE_EFI}" >&2
    exit 1
fi

WORK_DIR=$(mktemp -d -t lexell-uefi-XXXXXX)
trap 'rm -rf "${WORK_DIR}"' EXIT

ESP_ROOT="${WORK_DIR}/esp_root"
PART2_ROOT="${WORK_DIR}/part2_root"
mkdir -p "${ESP_ROOT}/EFI/BOOT" "${ESP_ROOT}/boot"
mkdir -p "${PART2_ROOT}/bin" "${PART2_ROOT}/etc" "${PART2_ROOT}/home"

if [ -n "${KERNEL_ELF:-}" ] && [ -f "${KERNEL_ELF}" ]; then
    cp "${KERNEL_ELF}" "${ESP_ROOT}/boot/kernel.elf"
else
    "${AS}" --64 "${KERNEL_POC}/boot/boot.S" -o "${WORK_DIR}/boot.o"
    python3 "${KERNEL_POC}/scripts/state_mark.py" --lxlc "${LEXELLC}" -o "${WORK_DIR}/state_mark.inc"
    "${AS}" --64 -I "${WORK_DIR}" "${KERNEL_POC}/boot/trap.S" -o "${WORK_DIR}/trap.o"
    "${LEXELLC}" "${KERNEL_POC}/kernel/boot.lxl" --kernel --emit-obj -O -L "${KERNEL_POC}/lib" -o "${WORK_DIR}/lexell_kernel.o"
    "${LD}" -m elf_x86_64 -nostdlib -static --no-undefined -z max-page-size=0x1000 \
        -T "${KERNEL_POC}/boot/kernel.ld" "${WORK_DIR}/boot.o" "${WORK_DIR}/trap.o" "${WORK_DIR}/lexell_kernel.o" \
        -o "${ESP_ROOT}/boot/kernel.elf"
fi

"${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/lexinit.c" -o "${ESP_ROOT}/boot/lexinit.elf"
"${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/lexfsd.c" -o "${ESP_ROOT}/boot/lexfsd.elf"

for bin_name in e1000e_drv igc_drv xhci_drv u_cat u_ls u_wc mini_sh; do
    "${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/${bin_name}.c" -o "${PART2_ROOT}/bin/${bin_name}"
    chmod 0755 "${PART2_ROOT}/bin/${bin_name}"
done

printf 'lexell-uefi-appliance\n' > "${PART2_ROOT}/etc/hostname"
printf 'Welcome to LexellKernel UEFI Appliance\n' > "${PART2_ROOT}/home/welcome.txt"

cp "${LIMINE_EFI}" "${ESP_ROOT}/EFI/BOOT/BOOTX64.EFI"
cat > "${ESP_ROOT}/boot/limine.conf" <<'EOF'
timeout: 0
serial: yes

/LexellKernel UEFI Appliance
    protocol: limine
    path: boot():/boot/kernel.elf
    module_path: boot():/boot/lexfsd.elf
    module_cmdline: lexfsd
    module_path: boot():/boot/lexinit.elf
    module_cmdline: lexinit_uefi
EOF

ESP_SECTORS=69632
PART2_START=71680
LEXCFG_MB=0
if [ -n "${LEXCFG_CONF}" ] && [ -f "${LEXCFG_CONF}" ]; then
    LEXCFG_MB=4
fi
PART2_MB=$((DISK_MB - 36 - LEXCFG_MB))
if [ "${PART2_MB}" -lt 16 ]; then
    echo "ERROR: DISK_MB=${DISK_MB} too small" >&2
    exit 1
fi
PART2_SECTORS=$((PART2_MB * 2048))

python3 "${SCRIPT_DIR}/make_fat32_esp.py" "${WORK_DIR}/esp.img" 34 "${ESP_ROOT}"
mke2fs -q -t "${PART2_FSTYPE}" -b 4096 -d "${PART2_ROOT}" "${WORK_DIR}/part2.img" "${PART2_MB}M"

mkdir -p "$(dirname -- "${OUT_IMG}")"
truncate -s "${DISK_MB}M" "${OUT_IMG}"
if [ "${LEXCFG_MB}" -gt 0 ]; then
    PART3_START=$((PART2_START + PART2_SECTORS))
    PART3_SECTORS=$((LEXCFG_MB * 2048))
    sfdisk -q "${OUT_IMG}" <<EOF
label: gpt
start=2048, size=${ESP_SECTORS}, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="EFI System"
start=${PART2_START}, size=${PART2_SECTORS}, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="LexellRoot"
start=${PART3_START}, size=${PART3_SECTORS}, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="LEXCFG"
EOF
    dd if="${WORK_DIR}/esp.img" of="${OUT_IMG}" bs=512 seek=2048 conv=notrunc status=none
    dd if="${WORK_DIR}/part2.img" of="${OUT_IMG}" bs=512 seek=${PART2_START} conv=notrunc status=none
    dd if="${LEXCFG_CONF}" of="${OUT_IMG}" bs=512 seek=${PART3_START} conv=notrunc status=none
else
    sfdisk -q "${OUT_IMG}" <<EOF
label: gpt
start=2048, size=${ESP_SECTORS}, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="EFI System"
start=${PART2_START}, size=${PART2_SECTORS}, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="LexellRoot"
EOF
    dd if="${WORK_DIR}/esp.img" of="${OUT_IMG}" bs=512 seek=2048 conv=notrunc status=none
    dd if="${WORK_DIR}/part2.img" of="${OUT_IMG}" bs=512 seek=${PART2_START} conv=notrunc status=none
fi
