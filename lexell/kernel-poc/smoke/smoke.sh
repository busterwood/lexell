#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo "Usage: $0 {link|run} [--overflow|--smp]"
}
fail() { echo "smoke: $*" >&2; exit 1; }
require() { command -v -- "$1" >/dev/null || fail "missing tool: $1"; }

case ${1-} in
    link|run) mode=$1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac
boot_flags=()
vcpus=1
expected='Stage 0 PASS'
expected_status=33  # isa-debug-exit: (0x10 << 1) | 1
case ${1-} in
    --overflow)
        shift
        boot_flags=(-DSMOKE_OVERFLOW)
        expected='Stage 0 PANIC: integer overflow'
        expected_status=37  # (0x12 << 1) | 1
        ;;
    --smp)
        shift
        boot_flags=(-DSMOKE_SMP)
        vcpus=2
        expected='Stage 0 SMP PASS: BSP 0x100000000 -> 0x100000001; AP 0x200000000 -> 0x200000001'
        ;;
esac
if (( $# )); then usage >&2; exit 2; fi

src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
lxlc=${LXLC:-"$src/../../compiler/out/lxlc"}
cc=${CC:-cc}
ld=${LD:-ld}
objdump=${OBJDUMP:-objdump}
readelf=${READELF:-readelf}
for tool in "$lxlc" "$cc" "$ld" "$objdump" "$readelf"; do require "$tool"; done

build=$(mktemp -d "${TMPDIR:-/tmp}/lexell-stage0.XXXXXXXX")
trap 'rm -rf -- "$build"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

"$lxlc" "$src/kernel.lxl" --kernel --emit-c >"$build/kernel.c"
"$cc" -m64 -c "${boot_flags[@]}" "$src/boot.S" -o "$build/boot.o"
"$cc" -m64 -std=c11 -O2 -ffreestanding -fno-stack-protector -fno-pic -fno-pie \
    -fcf-protection=none -mno-red-zone -mgeneral-regs-only -mcmodel=kernel \
    -c "$build/kernel.c" -o "$build/kernel.o"
"$ld" -m elf_x86_64 -nostdlib -static --no-undefined -z max-page-size=0x1000 \
    -T "$src/kernel.ld" "$build/boot.o" "$build/kernel.o" -o "$build/kernel.elf"
"$readelf" -h -l -sW "$build/kernel.elf" >"$build/elf.txt"
"$objdump" -d -Mintel "$build/kernel.elf" >"$build/disassembly.txt"
if [[ $mode == link ]]; then
    cat "$build/elf.txt" "$build/disassembly.txt"
    exit 0
fi

qemu=${QEMU:-qemu-system-x86_64}
xorriso=${XORRISO:-xorriso}
limine_dir=${LIMINE_DIR:-/usr/share/limine}
missing=()
for tool in "$qemu" "$xorriso" timeout; do
    command -v -- "$tool" >/dev/null || missing+=("$tool")
done
for file in limine-bios.sys limine-bios-cd.bin; do
    [[ -r "$limine_dir/$file" ]] || missing+=("$limine_dir/$file")
done
if (( ${#missing[@]} )); then
    fail "ELF linked and disassembled, but boot prerequisites are missing: ${missing[*]}"
fi

mkdir -p "$build/iso/boot"
cp -- "$build/kernel.elf" "$src/limine.conf" \
    "$limine_dir/limine-bios.sys" "$limine_dir/limine-bios-cd.bin" "$build/iso/boot/"
# El Torito CD boot does not use an MBR or require limine bios-install.
"$xorriso" -as mkisofs -R -b boot/limine-bios-cd.bin \
    -no-emul-boot -boot-load-size 4 -boot-info-table "$build/iso" -o "$build/smoke.iso"

status=0
timeout -k 2s "${QEMU_TIMEOUT:-30s}" "$qemu" \
    -accel tcg -smp "$vcpus" -m 128M -boot d -cdrom "$build/smoke.iso" \
    -display none -monitor none -serial stdio -no-reboot \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >"$build/serial.log" || status=$?
cat "$build/serial.log"
[[ $status == "$expected_status" ]] && tr -d '\r' <"$build/serial.log" | grep -Fx "$expected" >/dev/null \
    || fail "expected '$expected' and QEMU status $expected_status; got status $status"
