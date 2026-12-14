#!/usr/bin/env bash
set -euo pipefail

# Rootless Pure-64-bit UEFI GPT Disk Image Builder for LexellKernel
# Produces a 64 MiB GPT image:
#   Partition 1: 16 MiB FAT32 ESP (LBA 2048..34815) -> Limine BOOTX64.EFI + kernel.elf + lexinit.elf
#   Partition 2: 46 MiB ext2      (LBA 34816..129023, 4 KiB blocks) -> persistent /bin, /etc, /home
#
# Usage: bash scripts/build_uefi_disk.sh [output.img]

OUT_IMG="${1:-lexell-os.img}"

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
    "${AS}" --64 "${KERNEL_POC}/boot/trap.S" -o "${WORK_DIR}/trap.o"
    "${LEXELLC}" "${KERNEL_POC}/kernel/boot.lxl" --kernel --emit-obj -O -L "${KERNEL_POC}/lib" -o "${WORK_DIR}/lexell_kernel.o"
    "${LD}" -m elf_x86_64 -nostdlib -static --no-undefined -z max-page-size=0x1000 \
        -T "${KERNEL_POC}/boot/kernel.ld" "${WORK_DIR}/boot.o" "${WORK_DIR}/trap.o" "${WORK_DIR}/lexell_kernel.o" \
        -o "${ESP_ROOT}/boot/kernel.elf"
fi

"${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/lexinit.c" -o "${ESP_ROOT}/boot/lexinit.elf"
"${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/lexfsd.c" -o "${ESP_ROOT}/boot/lexfsd.elf"

for bin_name in e1000e_drv xhci_drv u_cat u_ls u_wc mini_sh; do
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

python3 "${SCRIPT_DIR}/make_fat32_esp.py" "${WORK_DIR}/esp.img" 34 "${ESP_ROOT}"
mke2fs -q -t ext2 -b 4096 -d "${PART2_ROOT}" "${WORK_DIR}/part2.img" 46M

mkdir -p "$(dirname -- "${OUT_IMG}")"
truncate -s 82M "${OUT_IMG}"
sfdisk -q "${OUT_IMG}" <<'EOF'
label: gpt
start=2048, size=69632, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="EFI System"
start=71680, size=94208, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="LexellRoot"
EOF

dd if="${WORK_DIR}/esp.img" of="${OUT_IMG}" bs=512 seek=2048 conv=notrunc status=none
dd if="${WORK_DIR}/part2.img" of="${OUT_IMG}" bs=512 seek=71680 conv=notrunc status=none
