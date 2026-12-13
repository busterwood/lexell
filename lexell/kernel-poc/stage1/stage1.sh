#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo "Usage: $0 {link|run}"
}
fail() { echo "stage1: $*" >&2; exit 1; }
require() { command -v -- "$1" >/dev/null || fail "missing tool: $1"; }

case ${1-} in
    link|run) mode=$1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac
if (( $# )); then usage >&2; exit 2; fi

src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
lxlc=${LXLC:-"$src/../../compiler/out/lxlc"}
lib_root=${LXL_KERNEL_LIB:-"$src/../lib"}
cc=${CC:-cc}
ld=${LD:-ld}
nm=${NM:-nm}
objdump=${OBJDUMP:-objdump}
readelf=${READELF:-readelf}
for tool in "$lxlc" "$cc" "$ld" "$nm" "$objdump" "$readelf"; do require "$tool"; done

build=$(mktemp -d "${TMPDIR:-/tmp}/lexell-stage1.XXXXXXXX")
trap 'rm -rf -- "$build"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

"$lxlc" "$src/logger.lxl" --kernel --emit-c -L "$lib_root" >"$build/kernel.c"
"$cc" -m64 -c "$src/boot.S" -o "$build/boot.o"
"$cc" -m64 -std=gnu11 -O2 -ffreestanding -fno-stack-protector -fno-pic -fno-pie \
    -fcf-protection=none -mno-red-zone -mgeneral-regs-only -mcmodel=kernel \
    -c "$build/kernel.c" -o "$build/kernel.o"
"$ld" -m elf_x86_64 -nostdlib -static --no-undefined -z max-page-size=0x1000 \
    -T "$src/kernel.ld" "$build/boot.o" "$build/kernel.o" -o "$build/kernel.elf"

"$readelf" -h -l -sW "$build/kernel.elf" >"$build/elf.txt"
"$objdump" -d -Mintel "$build/kernel.elf" >"$build/disassembly.txt"

if grep -Eiq $'\t(.*[[:space:]])?lock\\b' "$build/disassembly.txt"; then
    fail "kernel.elf must contain zero LOCK instructions"
fi
if grep -Eiq '\b[xyz]mm[0-9]+\b' "$build/disassembly.txt"; then
    fail "kernel.elf must contain zero XMM/YMM/ZMM instructions"
fi

syms=$("$nm" -P -g --defined-only "$build/kernel.elf")
for req_sym in _start bspMain ap1Main rt_kernel_panic; do
    if ! grep -Eq "^${req_sym}[[:space:]]+T[[:space:]]" <<<"$syms"; then
        fail "kernel.elf must export ${req_sym} as text symbol"
    fi
done

if [[ $mode == link ]]; then
    cat "$build/elf.txt"
    echo "PASS: Stage 1 link check (0 LOCK, 0 XMM/YMM, exports _start/bspMain/ap1Main/rt_kernel_panic)"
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
    fail "ELF linked and verified, but boot prerequisites are missing: ${missing[*]}"
fi

mkdir -p "$build/iso/boot"
cp -- "$build/kernel.elf" "$src/limine.conf" \
    "$limine_dir/limine-bios.sys" "$limine_dir/limine-bios-cd.bin" "$build/iso/boot/"
"$xorriso" -as mkisofs -R -b boot/limine-bios-cd.bin \
    -no-emul-boot -boot-load-size 4 -boot-info-table "$build/iso" -o "$build/stage1.iso"

status=0
timeout -k 2s "${QEMU_TIMEOUT:-30s}" "$qemu" \
    -accel tcg -smp 2 -m 128M -boot d -cdrom "$build/stage1.iso" \
    -display none -monitor none -serial stdio -no-reboot \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 </dev/null >"$build/serial.log" || status=$?
cat "$build/serial.log"

expected_status=33
clean_log=$(tr -d '\r' <"$build/serial.log")
[[ $status == "$expected_status" ]] \
    && grep -Fx '[core 1] AP online on independent 16 KiB stack' <<<"$clean_log" >/dev/null \
    && grep -Fx '[core 0] Stage 1 SPSC PASS' <<<"$clean_log" >/dev/null \
    || fail "expected Stage 1 serial markers and QEMU status $expected_status; got status $status"
