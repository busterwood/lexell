#!/usr/bin/env bash
set -euo pipefail

# Pure-UEFI USB stick image for LexellKernel.
#
#   Partition 1 (34 MiB FAT32 ESP):
#     EFI/BOOT/BOOTX64.EFI  Limine
#     boot/kernel.elf       LexellKernel
#     boot/usb_init.elf     /init for this image (starts xhci_drv + lexfsd)
#     boot/initrd.tar       /bin/{xhci_drv,lexfsd,mini_sh,...}
#   Partition 2 (ext4 rootfs):
#     /bin/busybox          BusyBox (if BUSYBOX_BIN or ~/Work/ref busybox exists)
#     /bin/{sh,ls,cat,...}  applet symlinks
#
# The kernel boots usb_init as mod0 with fd0/1/2 on the serial/framebuffer TTY;
# usb_init starts the Ring-3 xHCI driver, which exposes the stick through BOT
# mass storage as /dev/sda, then starts lexfsd to mount Partition 2 at /mnt,
# then runs an interactive BusyBox shell. USB HID keystrokes are injected into
# the same TTY by xhci_drv.
#
# Usage: bash scripts/build_usb_image.sh [output.img]
# Env:
#   DISK_MB=128             whole image size in MiB (min 64)
#   PART2_FSTYPE=ext4       ext4 or ext2
#   KERNEL_ELF=...          reuse a built kernel.elf
#   BUSYBOX_BIN=...         BusyBox binary for the rootfs /bin/busybox
#   LIMINE_EFI=...          Limine BOOTX64.EFI path (auto-detected if unset)
#   USB_ROOT_ID_BIND_PART=2 GPT entry index bound into /etc/usb_root_id (tests)
#   USB_SKIP_ROOT_ID=1      omit /etc/usb_root_id (fail-closed boot test)
#   USB_ROOT_ID_BAD=1       write a malformed /etc/usb_root_id (test)

OUT_IMG="${1:-lexell-usb.img}"
DISK_MB="${DISK_MB:-128}"
PART2_FSTYPE="${PART2_FSTYPE:-ext4}"

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
KERNEL_POC=$(cd -- "${SCRIPT_DIR}/.." && pwd)
REPO_ROOT=$(cd -- "${KERNEL_POC}/../.." && pwd)

export LXL_LIB="${LXL_LIB:-${REPO_ROOT}/lexell/lib}"
LEXELLC="${LEXELLC:-${REPO_ROOT}/lexell/compiler/out/lxlc}"
AS="${AS:-as}"
LD="${LD:-ld}"
MUSL_GCC="${MUSL_GCC:-musl-gcc}"
LIMINE_EFI="${LIMINE_EFI:-}"
if [ -z "${LIMINE_EFI}" ]; then
    for cand in \
        /usr/share/limine/BOOTX64.EFI \
        /usr/share/limine/BOOTX64.EFI.efi \
        /usr/lib/limine/BOOTX64.EFI \
        /usr/local/share/limine/BOOTX64.EFI \
        "${REPO_ROOT}/../limine/BOOTX64.EFI"; do
        if [ -f "${cand}" ]; then LIMINE_EFI="${cand}"; break; fi
    done
fi
if [ -z "${LIMINE_EFI}" ] || [ ! -f "${LIMINE_EFI}" ]; then
    echo "ERROR: Missing Limine UEFI bootloader (set LIMINE_EFI=/path/to/BOOTX64.EFI)" >&2
    exit 1
fi
ESP_SECTORS=69632
PART2_START=71680
if [ "${DISK_MB}" -lt 64 ]; then
    echo "ERROR: DISK_MB must be at least 64" >&2
    exit 1
fi

WORK_DIR=$(mktemp -d -t lexell-usb-XXXXXX)
trap 'rm -rf "${WORK_DIR}"' EXIT
ESP_ROOT="${WORK_DIR}/esp_root"
INITRD_ROOT="${WORK_DIR}/initrd_root"
PART2_ROOT="${WORK_DIR}/part2_root"
mkdir -p "${ESP_ROOT}/EFI/BOOT" "${ESP_ROOT}/boot"
mkdir -p "${INITRD_ROOT}/bin" "${INITRD_ROOT}/etc"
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

for name in usb_init xhci_drv lexfsd mini_sh u_ls u_cat u_wc; do
    "${MUSL_GCC}" -static -O2 "${KERNEL_POC}/userspace/${name}.c" -o "${WORK_DIR}/${name}"
done
cp "${WORK_DIR}/usb_init" "${ESP_ROOT}/boot/usb_init.elf"
cp "${WORK_DIR}/xhci_drv" "${INITRD_ROOT}/bin/xhci_drv"
cp "${WORK_DIR}/lexfsd" "${INITRD_ROOT}/bin/lexfsd"
cp "${WORK_DIR}/mini_sh" "${INITRD_ROOT}/bin/mini_sh"
cp "${WORK_DIR}/u_ls" "${INITRD_ROOT}/bin/ls"
cp "${WORK_DIR}/u_cat" "${INITRD_ROOT}/bin/cat"
cp "${WORK_DIR}/u_wc" "${INITRD_ROOT}/bin/wc"
chmod 0755 "${ESP_ROOT}/boot/usb_init.elf" "${INITRD_ROOT}/bin/"*
printf 'Welcome to LexellKernel USB\n' > "${INITRD_ROOT}/etc/motd"

BUSYBOX_BIN="${BUSYBOX_BIN:-}"
if [ "${USB_FORCE_MINI_SH:-0}" = "1" ]; then
    BUSYBOX_BIN=""
elif [ -z "${BUSYBOX_BIN}" ]; then
    if command -v busybox >/dev/null 2>&1; then
        BUSYBOX_BIN=$(command -v busybox)
    elif [ -x "${REPO_ROOT}/../ref/busybox-dl/busybox/busybox" ]; then
        BUSYBOX_BIN="${REPO_ROOT}/../ref/busybox-dl/busybox/busybox"
    fi
fi

HAVE_BUSYBOX=0
if [ -n "${BUSYBOX_BIN}" ] && [ -f "${BUSYBOX_BIN}" ]; then
    if python3 - "${BUSYBOX_BIN}" "${INITRD_ROOT}" "${PART2_ROOT}" <<'PY2'
import shutil
import subprocess
import sys
from pathlib import Path

bb = Path(sys.argv[1])
initrd = Path(sys.argv[2])
rootfs = Path(sys.argv[3])
res = subprocess.run(["ldd", str(bb)], capture_output=True, text=True, check=False)
combined = (res.stdout or "") + (res.stderr or "")
if res.returncode != 0 and "not a dynamic executable" not in combined and "statically linked" not in combined:
    print(f"ldd failed for {bb}: {combined.strip()}", file=sys.stderr)
    sys.exit(1)
libs = []
for line in res.stdout.splitlines():
    line = line.strip()
    if not line or "linux-vdso" in line:
        continue
    if "not found" in line:
        print(f"unresolved BusyBox dependency: {line}", file=sys.stderr)
        sys.exit(1)
    if " => " in line:
        _, rhs = line.split(" => ", 1)
        path_str = rhs.split(" (", 1)[0].strip()
    elif line.startswith("/"):
        path_str = line.split(" (", 1)[0].strip()
    else:
        continue
    if not path_str.startswith("/"):
        print(f"cannot resolve BusyBox dependency: {line}", file=sys.stderr)
        sys.exit(1)
    src = Path(path_str).resolve()
    if not src.is_file():
        print(f"missing BusyBox dependency file: {path_str}", file=sys.stderr)
        sys.exit(1)
    libs.append((path_str, src))
for path_str, src in libs:
    if path_str.endswith("ld-linux-x86-64.so.2"):
        dests = [initrd / "lib64" / "ld-linux-x86-64.so.2", rootfs / "lib64" / "ld-linux-x86-64.so.2"]
    else:
        rel = path_str.lstrip("/")
        dests = [initrd / rel, rootfs / rel]
    for dst in dests:
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
PY2
    then
        HAVE_BUSYBOX=1
    else
        echo "[usb] WARN: BusyBox at ${BUSYBOX_BIN} is unusable (dependency validation failed); falling back to /bin/mini_sh" >&2
    fi
fi

if [ "${HAVE_BUSYBOX}" -eq 1 ]; then
    cp "${BUSYBOX_BIN}" "${PART2_ROOT}/bin/busybox"
    chmod 0755 "${PART2_ROOT}/bin/busybox"
    for app in sh ash ls cat echo printf cp mv rm mkdir rmdir ln touch chmod chown \
               find grep egrep fgrep sed awk cut sort uniq head tail wc tee tr xargs \
               tar gzip gunzip zcat bzip2 bunzip2 xz unxz unzip vi less more ps kill \
               killall sleep date uname hostname id whoami pwd env which basename \
               dirname realpath readlink stat df du free uptime dmesg mount umount \
               ip ifconfig route ping nc wget httpd telnet hexdump xxd od dd md5sum \
               sha256sum base64 diff cmp test "[" true false yes seq expr bc dc \
               mktemp nohup timeout top watch chgrp install mkfifo sync taskset lsof \
               lsblk lsmod lspci lsscsi lsusb blkid fdisk sfdisk; do
        ln -sf busybox "${PART2_ROOT}/bin/${app}"
    done
    echo "[usb] BusyBox rootfs: ${BUSYBOX_BIN}"
else
    echo "[usb] WARN: no BusyBox found; falling back to /bin/mini_sh" >&2
    cp "${WORK_DIR}/mini_sh" "${PART2_ROOT}/bin/mini_sh"
    cp "${WORK_DIR}/u_ls" "${PART2_ROOT}/bin/ls"
    cp "${WORK_DIR}/u_cat" "${PART2_ROOT}/bin/cat"
    cp "${WORK_DIR}/u_wc" "${PART2_ROOT}/bin/wc"
    chmod 0755 "${PART2_ROOT}/bin/"*
fi
printf 'root:x:0:0:root:/home:/bin/sh\n' > "${INITRD_ROOT}/etc/passwd"
printf 'root:x:0:\n' > "${INITRD_ROOT}/etc/group"
printf 'root:x:0:0:root:/home:/bin/sh\n' > "${PART2_ROOT}/etc/passwd"
printf 'root:x:0:\n' > "${PART2_ROOT}/etc/group"
if [ -n "${EXTRA_ROOTFS_DIR:-}" ] && [ -d "${EXTRA_ROOTFS_DIR}" ]; then
    cp -a "${EXTRA_ROOTFS_DIR}/." "${PART2_ROOT}/"
fi
if [ -n "${USB_INIT_EXEC:-}" ]; then
    printf '%s\n' "${USB_INIT_EXEC}" > "${PART2_ROOT}/etc/usb_init.exec"
fi
printf 'lexell-usb\n' > "${PART2_ROOT}/etc/hostname"
printf 'Welcome to LexellKernel USB (persistent ext4 root on USB)\n' > "${PART2_ROOT}/home/welcome.txt"

# Stable boot identity: the root partition's unique GPT GUID. The initrd
# carries its on-disk byte representation so xhci_drv selects only the USB disk
# that belongs to this booted image, never an unrelated attached disk.
ROOT_PART_GUID=$(python3 -c 'import uuid; print(uuid.uuid4())')
ROOT_PART_GUID_RAW=$(python3 - "${ROOT_PART_GUID}" <<'PYGUID'
import sys, uuid
u = uuid.UUID(sys.argv[1])
b = u.bytes
raw = b[0:4][::-1] + b[4:6][::-1] + b[6:8][::-1] + b[8:16]
print(raw.hex())
PYGUID
)
BIND_PART="${USB_ROOT_ID_BIND_PART:-2}"
if [ "${USB_SKIP_ROOT_ID:-0}" = "1" ]; then
    rm -f "${INITRD_ROOT}/etc/usb_root_id"
elif [ "${USB_ROOT_ID_BAD:-0}" = "1" ]; then
    printf 'part=2\nguid=not-a-valid-guid\n' > "${INITRD_ROOT}/etc/usb_root_id"
else
    printf 'part=%s\nguid=%s\n' "${BIND_PART}" "${ROOT_PART_GUID_RAW}" > "${INITRD_ROOT}/etc/usb_root_id"
fi

python3 - "${INITRD_ROOT}" "${ESP_ROOT}/boot/initrd.tar" <<'PY'
import io
import sys
import tarfile
from pathlib import Path

root = Path(sys.argv[1])
out = Path(sys.argv[2])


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


with tarfile.open(out, "w", format=tarfile.USTAR_FORMAT) as tf:
    for p in sorted(root.rglob("*")):
        if p.is_file():
            rel = str(p.relative_to(root))
            mode = 0o755 if (rel.startswith("bin/") or rel.startswith("usr/lib/") or rel.startswith("lib64/")) else 0o644
            add_bytes(tf, rel, p.read_bytes(), mode)
PY

cp "${LIMINE_EFI}" "${ESP_ROOT}/EFI/BOOT/BOOTX64.EFI"
cat > "${ESP_ROOT}/boot/limine.conf" <<'EOF'
timeout: 0
serial: yes

/LexellKernel USB
    protocol: limine
    path: boot():/boot/kernel.elf
    module_path: boot():/boot/usb_init.elf
    module_cmdline: usb_init
    module_path: boot():/boot/initrd.tar
    module_cmdline: initrd
EOF

python3 "${SCRIPT_DIR}/make_fat32_esp.py" "${WORK_DIR}/esp.img" 34 "${ESP_ROOT}"
PART2_MB=$((DISK_MB - 36))
PART2_SECTORS=$((PART2_MB * 2048))
mke2fs -q -t "${PART2_FSTYPE}" -b 4096 -d "${PART2_ROOT}" "${WORK_DIR}/part2.img" "${PART2_MB}M"

mkdir -p "$(dirname -- "${OUT_IMG}")"
truncate -s "${DISK_MB}M" "${OUT_IMG}"
sfdisk -q "${OUT_IMG}" <<EOF
label: gpt
start=2048, size=${ESP_SECTORS}, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="EFI System"
start=${PART2_START}, size=${PART2_SECTORS}, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="LexellRoot", uuid=${ROOT_PART_GUID}
EOF
dd if="${WORK_DIR}/esp.img" of="${OUT_IMG}" bs=512 seek=2048 conv=notrunc status=none
dd if="${WORK_DIR}/part2.img" of="${OUT_IMG}" bs=512 seek=${PART2_START} conv=notrunc status=none
echo "Built LexellKernel UEFI USB image: ${OUT_IMG} (${DISK_MB} MiB, ${PART2_FSTYPE} root ${PART2_MB} MiB)"
