#!/usr/bin/env bash
set -euo pipefail

# Build & boot LexellKernel in interactive COM1 TTY mode (no mod1, fd 0 -> FD_SERIAL)
# Usage: run_interactive.sh [--smoke] [--emit-c|--emit-obj]

SMOKE=0
BUILD_MODE_FLAG="--emit-obj"
for arg in "$@"; do
    case "$arg" in
        --smoke)    SMOKE=1 ;;
        --emit-c)   BUILD_MODE_FLAG="--emit-c" ;;
        --emit-obj) BUILD_MODE_FLAG="--emit-obj" ;;
        -h|--help)
            echo "Usage: $0 [--smoke] [--emit-c|--emit-obj]"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
KERNEL_POC=$(cd -- "$SCRIPT_DIR/.." && pwd)
REPO_ROOT=$(cd -- "$KERNEL_POC/../.." && pwd)
cd "$KERNEL_POC"

export LXL_LIB="${LXL_LIB:-${REPO_ROOT}/lexell/lib}"
LEXELLC="${LEXELLC:-${REPO_ROOT}/lexell/compiler/out/lxlc}"
CC="${CC:-cc}"
MUSL_GCC="${MUSL_GCC:-musl-gcc}"
LIMINE_DIR="${LIMINE_DIR:-/usr/share/limine}"

WORK_DIR=$(mktemp -d -t lexell-interactive-XXXXXX)
cleanup() {
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

KBUILD="${WORK_DIR}/kbuild"
ISO_ROOT="${WORK_DIR}/iso_root"
BIN_DIR="${WORK_DIR}/initrd_bins"
mkdir -p "${ISO_ROOT}/boot" "${BIN_DIR}"

echo "[1/5] Building kernel.elf (${BUILD_MODE_FLAG})..."
BUILD_DIR="$KBUILD" bash "${SCRIPT_DIR}/build_and_run_qemu.sh" --link-only "${BUILD_MODE_FLAG}" >/dev/null
cp "${KBUILD}/iso_root/boot/kernel.elf" "${ISO_ROOT}/boot/kernel.elf"

echo "[2/5] Building mini_sh.elf & initrd binaries..."
"${MUSL_GCC}" -static -O2 userspace/mini_sh.c -o "${ISO_ROOT}/boot/mini_sh.elf"
"${MUSL_GCC}" -static -O2 userspace/u_ls.c -o "${BIN_DIR}/ls"
"${MUSL_GCC}" -static -O2 userspace/u_cat.c -o "${BIN_DIR}/cat"
"${MUSL_GCC}" -static -O2 userspace/u_wc.c -o "${BIN_DIR}/wc"
"${LEXELLC}" userspace/hello_lexell.lxl --native -o "${BIN_DIR}/hello_lexell"

echo "[3/5] Packaging ustar initrd.tar..."
python3 - "${BIN_DIR}" "${ISO_ROOT}/boot/initrd.tar" <<'PY'
import io
import sys
import tarfile
from pathlib import Path

bin_dir = Path(sys.argv[1])
out_tar = Path(sys.argv[2])
motd = b"Welcome to LexellKernel 0.1.0 (shared-nothing, 0 locks, 2 x 16 KiB stacks)\n"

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

with tarfile.open(out_tar, "w", format=tarfile.USTAR_FORMAT) as tf:
    add_bytes(tf, "etc/motd", motd, 0o644)
    for name in ("ls", "cat", "wc", "hello_lexell"):
        add_bytes(tf, f"bin/{name}", (bin_dir / name).read_bytes(), 0o755)
PY

echo "[4/5] Building Limine ISO (interactive TTY mode, no mod1)..."
cat > "${ISO_ROOT}/boot/limine.conf" <<'EOF'
timeout: 0

/LexellKernel
    protocol: limine
    kernel_path: boot():/boot/kernel.elf
    module_path: boot():/boot/mini_sh.elf
    module_cmdline: mini_sh
    module_path: boot():/boot/initrd.tar
    module_cmdline: initrd
EOF

cp "${LIMINE_DIR}/limine-bios.sys" "${LIMINE_DIR}/limine-bios-cd.bin" "${ISO_ROOT}/boot/"
xorriso -as mkisofs -b boot/limine-bios-cd.bin \
    -no-emul-boot -boot-load-size 4 -boot-info-table \
    "${ISO_ROOT}" -o "${WORK_DIR}/kernel.iso" >/dev/null 2>&1
limine bios-install "${WORK_DIR}/kernel.iso" >/dev/null 2>&1 || true

python3 -c 'import sys; open(sys.argv[1], "wb").write(b"\0" * (1024 * 1024))' "${WORK_DIR}/disk.raw"

QEMU_ARGS=(
    -enable-kvm
    -cpu host
    -smp 2
    -m 512M
    -serial mon:stdio
    -no-reboot
    -display none
    -device isa-debug-exit,iobase=0xf4,iosize=0x04
    -drive "file=${WORK_DIR}/disk.raw,if=none,id=nvm,format=raw"
    -device virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on
    -cdrom "${WORK_DIR}/kernel.iso"
)

if [ "${SMOKE}" -eq 1 ]; then
    echo "[5/5] Running headless interactive TTY RX smoke test..."
    SMOKE_LOG="${WORK_DIR}/smoke.log"
    set +e
    (
        sleep 1
        printf 'uname\nls /bin\nls /proc\ncat /etc/motd\n/bin/hello_lexell\nexit\n'
        sleep 1
    ) | timeout 30 qemu-system-x86_64 "${QEMU_ARGS[@]}" > "${SMOKE_LOG}" 2>&1
    RC=$?
    set -e
    cat "${SMOKE_LOG}" | tr -d '\r'
    if [ "${RC}" -ne 33 ]; then
        echo "FAIL: interactive smoke QEMU exited with ${RC} (expected 33)" >&2
        exit 1
    fi
    for marker in \
        "[core 0] interactive serial console mode (fd 0 -> COM1 TTY)" \
        "lexell# " \
        "LexellKernel lexell-2core 0.1.0-shared-nothing" \
        "hello_lexell" \
        "ffdc" \
        "Welcome to LexellKernel 0.1.0" \
        "[hello_lexell @ core 0] native Lexell ELF64 running in Ring 3 on LexellKernel! fib(20)=6765 sum=4950" \
        "[core 0] process exited cleanly with status 0"
    do
        if ! grep -Fq "${marker}" "${SMOKE_LOG}"; then
            echo "FAIL: interactive smoke log missing marker: ${marker}" >&2
            exit 1
        fi
    done
    echo "PASS: Interactive COM1 TTY RX smoke test passed!"
    exit 0
else
    echo "[5/5] Booting interactive LexellKernel (type 'exit' or Ctrl-A x to quit)..."
    set +e
    qemu-system-x86_64 "${QEMU_ARGS[@]}"
    RC=$?
    set -e
    if [ "${RC}" -eq 33 ]; then
        exit 0
    fi
    exit "${RC}"
fi
