#!/usr/bin/env bash
set -euo pipefail

# Build & QEMU test harness for LexellKernel 2-Core PoC
# Usage: build_and_run_qemu.sh [--link-only] [--emit-c|--emit-obj] [--profile full|server]

LINK_ONLY=0
EMIT_C=0
PROFILE="full"
while [ "$#" -gt 0 ]; do
    case "$1" in
        --link-only) LINK_ONLY=1 ;;
        --emit-c)    EMIT_C=1 ;;
        --emit-obj)  EMIT_C=0 ;;
        --profile)
            shift
            if [ "$#" -eq 0 ]; then
                echo "Missing argument for --profile (expected full or server)" >&2
                exit 2
            fi
            PROFILE="$1"
            ;;
        --profile=*)
            PROFILE="${1#--profile=}"
            ;;
        -h|--help)
            echo "Usage: $0 [--link-only] [--emit-c|--emit-obj] [--profile full|server]"
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 2
            ;;
    esac
    shift
done

if [ "${PROFILE}" != "full" ] && [ "${PROFILE}" != "server" ]; then
    echo "Unknown profile: ${PROFILE} (expected full or server)" >&2
    exit 2
fi

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
KERNEL_POC=$(cd -- "$SCRIPT_DIR/.." && pwd)
REPO_ROOT=$(cd -- "$KERNEL_POC/../.." && pwd)
cd "$KERNEL_POC"

export LXL_LIB="${LXL_LIB:-${REPO_ROOT}/lexell/lib}"
LEXELLC="${LEXELLC:-${REPO_ROOT}/lexell/compiler/out/lxlc}"
AS="${AS:-as}"
CC="${CC:-cc}"
LD="${LD:-ld}"
NM="${NM:-nm}"
OBJDUMP="${OBJDUMP:-objdump}"
READELF="${READELF:-readelf}"
BUILD_DIR="${BUILD_DIR:-build}"
ISO_ROOT="${BUILD_DIR}/iso_root"
LIMINE_DIR="${LIMINE_DIR:-/usr/share/limine}"

mkdir -p "${BUILD_DIR}" "${ISO_ROOT}/boot"

echo "[1/6] Building Ring-3 test payloads..."
"${CC}" -nostdlib -static -O2 -fno-stack-protector -fno-pie -no-pie userspace/lexell_ring_worker.c -o "${ISO_ROOT}/boot/lexell_ring_worker.elf"
if [ "${LINK_ONLY}" -eq 0 ]; then
    musl-gcc -static -O2 userspace/hello_wc_musl.c -o "${ISO_ROOT}/boot/hello_wc_musl.elf"
elif command -v musl-gcc >/dev/null 2>&1; then
    musl-gcc -static -O2 userspace/hello_wc_musl.c -o "${ISO_ROOT}/boot/hello_wc_musl.elf"
fi

if [ "${LINK_ONLY}" -eq 0 ]; then
    echo "[2/6] Creating 64 MiB test VirtIO disk image (disk.raw)..."
    if [ ! -f "${BUILD_DIR}/disk.raw" ]; then
        python3 -c '
import sys
line = b"lexell shared-nothing single-stack kernel line test 0123456789!\n" # 64 bytes exact
with open(sys.argv[1], "wb") as f:
    f.write(line * (1024 * 1024)) # 64 MiB = 1,048,576 lines (first 1 MiB = 16,384 lines)
' "${BUILD_DIR}/disk.raw"
    fi
else
    echo "[2/6] Skipping 64 MiB disk image creation (--link-only)..."
fi

echo "[3/6] Assembling x86_64 Limine bootstrap & single-stack trap stubs..."
"${AS}" --64 boot/boot.S -o "${BUILD_DIR}/boot.o"
python3 scripts/state_mark.py --lxlc "${LEXELLC}" -o "${BUILD_DIR}/state_mark.inc"
"${AS}" --64 -I "${BUILD_DIR}" boot/trap.S -o "${BUILD_DIR}/trap.o"

KERNEL_ENTRY="kernel/boot.lxl"
if [ "${PROFILE}" = "server" ]; then
    SRC_STAGE="${BUILD_DIR}/src_server"
    rm -rf "${SRC_STAGE}"
    mkdir -p "${SRC_STAGE}"
    cp kernel/*.lxl "${SRC_STAGE}/"
    rm -f "${SRC_STAGE}/lexvm.lxl" "${SRC_STAGE}/vm_ept.lxl" \
          "${SRC_STAGE}/fb.lxl" "${SRC_STAGE}/lpar.lxl" "${SRC_STAGE}/ps2.lxl"
    cp kernel/profiles/server/virt_mod.lxl "${SRC_STAGE}/virt_mod.lxl"
    cp kernel/profiles/server/desktop_mod.lxl "${SRC_STAGE}/desktop_mod.lxl"
    KERNEL_ENTRY="${SRC_STAGE}/boot.lxl"
fi

if [ "${EMIT_C}" -eq 0 ]; then
    echo "[4/6] Compiling Lexell kernel modules (--kernel --emit-obj -O, profile=${PROFILE}, zero-GCC)..."
    "${LEXELLC}" "${KERNEL_ENTRY}" --kernel --emit-obj -O -L lib -o "${BUILD_DIR}/lexell_kernel.o"
else
    echo "[4/6] Compiling Lexell kernel modules (--kernel --emit-c GPR-only mode, profile=${PROFILE})..."
    "${LEXELLC}" "${KERNEL_ENTRY}" --kernel --emit-c -L lib > "${BUILD_DIR}/lexell_kernel.c"
    "${CC}" -m64 -std=gnu11 -O2 -ffreestanding -fno-stack-protector -fno-pic -fno-pie \
        -fcf-protection=none -mno-red-zone -mgeneral-regs-only -mcmodel=kernel \
        -c "${BUILD_DIR}/lexell_kernel.c" -o "${BUILD_DIR}/lexell_kernel.o"
fi

echo "[5/6] Linking higher-half kernel.elf & verifying ABI/0-LOCK/0-XMM/symbols..."
"${LD}" -m elf_x86_64 -nostdlib -static --no-undefined -z max-page-size=0x1000 \
    -T boot/kernel.ld "${BUILD_DIR}/boot.o" "${BUILD_DIR}/trap.o" "${BUILD_DIR}/lexell_kernel.o" \
    -o "${ISO_ROOT}/boot/kernel.elf"

"${READELF}" -h -l -S -W "${ISO_ROOT}/boot/kernel.elf" > "${BUILD_DIR}/kernel.readelf.txt"
"${OBJDUMP}" -d -Mintel "${ISO_ROOT}/boot/kernel.elf" > "${BUILD_DIR}/kernel.disasm.txt"
# Strip the non-executable 32-byte `lxl_swap_info` data header in `boot/trap.S` before scanning instructions.
awk '
    /^[0-9a-fA-F]+[[:space:]]+<lxl_swap_info>:[[:space:]]*$/ { skip = 1; next }
    skip && /^[0-9a-fA-F]+[[:space:]]+<[^>]+>:[[:space:]]*$/ { skip = 0 }
    !skip { print }
' "${BUILD_DIR}/kernel.disasm.txt" > "${BUILD_DIR}/kernel.code_disasm.txt"

if grep -Eiq $'\t(.*[[:space:]])?lock\\b' "${BUILD_DIR}/kernel.code_disasm.txt"; then
    echo "FAIL: unexpected LOCK instruction found in kernel.elf!" >&2
    grep -Ein $'\t(.*[[:space:]])?lock\\b' "${BUILD_DIR}/kernel.code_disasm.txt" >&2 || true
    exit 1
fi
if grep -Eiq '\bxchg[bwlq]?[[:space:]]+.*\(' "${BUILD_DIR}/kernel.code_disasm.txt" || \
   grep -Eiq '\bxchg[[:space:]]+.*\[' "${BUILD_DIR}/kernel.code_disasm.txt"; then
    echo "FAIL: unexpected memory-operand XCHG instruction found in kernel.elf!" >&2
    grep -Ein '\bxchg[bwlq]?[[:space:]]+.*\(' "${BUILD_DIR}/kernel.code_disasm.txt" >&2 || true
    grep -Ein '\bxchg[[:space:]]+.*\[' "${BUILD_DIR}/kernel.code_disasm.txt" >&2 || true
    exit 1
fi
echo "VERIFIED: 0 atomic LOCK and 0 memory-operand XCHG instructions in kernel.elf"

if grep -Eiq '\b[xyz]mm[0-9]+\b' "${BUILD_DIR}/kernel.code_disasm.txt"; then
    echo "FAIL: unexpected XMM/YMM/ZMM instruction found in kernel.elf!" >&2
    grep -Ein '\b[xyz]mm[0-9]+\b' "${BUILD_DIR}/kernel.code_disasm.txt" >&2 || true
    exit 1
fi
echo "VERIFIED: 0 XMM/YMM/ZMM instructions in kernel.elf"

SYMS=$("${NM}" -P -g --defined-only "${ISO_ROOT}/boot/kernel.elf")
REQ_SYMS=(
    _start_bsp
    bspMain
    ap1Main
    onSyscallTrap
    onTimerPreempt
    onVirtioBlkIrq
    onUserFault
    syscall_entry
    isr_apic_timer
    isr_virtio_blk
    isr_nvme_irq
    isr_vfio_irq
    lxl_resume_tcb
    rt_kernel_panic
)
for req_sym in "${REQ_SYMS[@]}"; do
    if ! grep -Eq "^${req_sym}[[:space:]]+T[[:space:]]" <<<"${SYMS}"; then
        echo "FAIL: kernel.elf missing required exported text symbol: ${req_sym}" >&2
        exit 1
    fi
done
echo "VERIFIED: all ${#REQ_SYMS[@]} required symbols exported in kernel.elf"

if [ "${PROFILE}" = "server" ]; then
    ALL_SYMS=$("${NM}" -P --defined-only "${ISO_ROOT}/boot/kernel.elf")
    if grep -E '^[^ ]*_(lexvm|vm_ept|fb|lpar|ps2)_[^ ]*[[:space:]]+[Tt][[:space:]]' <<<"${ALL_SYMS}"; then
        echo "FAIL: server profile kernel.elf unexpectedly contains excluded virt/desktop symbols!" >&2
        exit 1
    fi
    echo "VERIFIED: 0 lexvm/vm_ept/fb/lpar/ps2 functions in server profile kernel.elf"
fi

if [ "${LINK_ONLY}" -eq 1 ]; then
    echo "PASS: Full kernel --link-only verification complete (${ISO_ROOT}/boot/kernel.elf)"
    exit 0
fi

echo "[6/6] Packaging bootable Limine ISO & launching 2-core QEMU/KVM..."
cp boot/limine.conf "${ISO_ROOT}/boot/limine.conf"
cp "${LIMINE_DIR}/limine-bios.sys" "${LIMINE_DIR}/limine-bios-cd.bin" "${ISO_ROOT}/boot/"

xorriso -as mkisofs -b boot/limine-bios-cd.bin \
    -no-emul-boot -boot-load-size 4 -boot-info-table \
    "${ISO_ROOT}" -o "${BUILD_DIR}/kernel.iso"

limine bios-install "${BUILD_DIR}/kernel.iso" 2>/dev/null || true

if [ ! -t 0 ]; then
    exec qemu-system-x86_64 \
        -enable-kvm -cpu host -smp 2 -m 512M \
        -serial stdio -no-reboot -display none \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
        -drive file="${BUILD_DIR}/disk.raw",if=none,id=nvm,format=raw \
        -device virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on \
        -cdrom "${BUILD_DIR}/kernel.iso" </dev/null
else
    exec qemu-system-x86_64 \
        -enable-kvm -cpu host -smp 2 -m 512M \
        -serial stdio -no-reboot -display none \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
        -drive file="${BUILD_DIR}/disk.raw",if=none,id=nvm,format=raw \
        -device virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on \
        -cdrom "${BUILD_DIR}/kernel.iso"
fi
