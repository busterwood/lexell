#!/usr/bin/env bash
set -euo pipefail

# build_stage1_dogfood.sh -- Build a bootable UEFI/GPT LexOS Headless Server
# dogfood image bundling static web content (/srv/www), lexdb (/var/lib/lexdb),
# and optional unmodified Go lexmail (/usr/bin/lexmail).
#
# Usage:
#   scripts/build_stage1_dogfood.sh [options]
#
# Options:
#   --size SIZE            total disk size passed to build_lexos_image.sh (default: 512M)
#   --out PATH             output raw GPT image path (default: /tmp/lexos-stage1-dogfood.img)
#   --site-dir DIR         static site directory copied to /srv/www
#                          (default: /home/chris/Work/lexell-site if present)
#   --lexmail-bin PATH     Go lexmail binary to stage at /usr/bin/lexmail
#                          (default: /home/chris/Work/lexmail/lexmail if present)
#   --no-lexmail           omit lexmail even if detected on the host
#   --check                run build_lexos_image.sh --check after building
#   --kernel-elf PATH      reuse a built kernel.elf
#   --lexfsd-elf PATH      reuse a built lexfsd.elf
#   --lexinit-elf PATH     reuse a built lexinit.elf
#   -h, --help             show this help

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

SIZE="512M"
OUT_IMG="/tmp/lexos-stage1-dogfood.img"
SITE_DIR=""
SITE_DIR_EXPLICIT=0
LEXMAIL_BIN=""
LEXMAIL_EXPLICIT=0
NO_LEXMAIL=0
RUN_CHECK=0
KERNEL_ELF="${KERNEL_ELF:-}"
LEXFSD_ELF="${LEXFSD_ELF:-}"
LEXINIT_ELF="${LEXINIT_ELF:-}"

usage() { sed -n '4,23p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
log() { echo "[stage1] $*"; }
die() { echo "[stage1] ERROR: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --size) [ $# -ge 2 ] || die "--size needs a value"; SIZE="$2"; shift 2 ;;
        --size=*) SIZE="${1#*=}"; shift ;;
        --out) [ $# -ge 2 ] || die "--out needs a value"; OUT_IMG="$2"; shift 2 ;;
        --out=*) OUT_IMG="${1#*=}"; shift ;;
        --site-dir) [ $# -ge 2 ] || die "--site-dir needs a value"; SITE_DIR="$2"; SITE_DIR_EXPLICIT=1; shift 2 ;;
        --site-dir=*) SITE_DIR="${1#*=}"; SITE_DIR_EXPLICIT=1; shift ;;
        --lexmail-bin) [ $# -ge 2 ] || die "--lexmail-bin needs a value"; LEXMAIL_BIN="$2"; LEXMAIL_EXPLICIT=1; NO_LEXMAIL=0; shift 2 ;;
        --lexmail-bin=*) LEXMAIL_BIN="${1#*=}"; LEXMAIL_EXPLICIT=1; NO_LEXMAIL=0; shift ;;
        --no-lexmail) NO_LEXMAIL=1; shift ;;
        --check) RUN_CHECK=1; shift ;;
        --kernel-elf) [ $# -ge 2 ] || die "--kernel-elf needs a value"; KERNEL_ELF="$2"; shift 2 ;;
        --kernel-elf=*) KERNEL_ELF="${1#*=}"; shift ;;
        --lexfsd-elf) [ $# -ge 2 ] || die "--lexfsd-elf needs a value"; LEXFSD_ELF="$2"; shift 2 ;;
        --lexfsd-elf=*) LEXFSD_ELF="${1#*=}"; shift ;;
        --lexinit-elf) [ $# -ge 2 ] || die "--lexinit-elf needs a value"; LEXINIT_ELF="$2"; shift 2 ;;
        --lexinit-elf=*) LEXINIT_ELF="${1#*=}"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1 (try --help)" ;;
    esac
done

if [ "${SITE_DIR_EXPLICIT}" -eq 1 ]; then
    [ -d "${SITE_DIR}" ] || die "--site-dir not a directory: ${SITE_DIR}"
elif [ -d "/home/chris/Work/lexell-site" ]; then
    SITE_DIR="/home/chris/Work/lexell-site"
fi

if [ "${NO_LEXMAIL}" -eq 0 ]; then
    if [ "${LEXMAIL_EXPLICIT}" -eq 1 ]; then
        [ -f "${LEXMAIL_BIN}" ] || die "--lexmail-bin not found: ${LEXMAIL_BIN}"
    elif [ -f "/home/chris/Work/lexmail/lexmail" ]; then
        LEXMAIL_BIN="/home/chris/Work/lexmail/lexmail"
    fi
fi

WORK_DIR="$(mktemp -d -t lexos-stage1-XXXXXX)"
cleanup() { rm -rf "${WORK_DIR}"; }
trap cleanup EXIT INT TERM

OVERLAY="${WORK_DIR}/overlay"
mkdir -p "${OVERLAY}/srv/www" "${OVERLAY}/var/lib/lexdb" "${OVERLAY}/etc" "${OVERLAY}/usr/bin"

# ---- /srv/www ---------------------------------------------------------------
if [ -n "${SITE_DIR}" ]; then
    log "staging site from ${SITE_DIR} -> /srv/www"
    python3 - "${SITE_DIR}" "${OVERLAY}/srv/www" <<'PYCOPY'
import shutil, sys
from pathlib import Path

src = Path(sys.argv[1])
dst = Path(sys.argv[2])
skip = {".git", ".wrangler", ".cloudflare", "node_modules"}

for item in src.iterdir():
    if item.name in skip:
        continue
    target = dst / item.name
    if item.is_dir():
        shutil.copytree(
            item,
            target,
            ignore=shutil.ignore_patterns(".git", ".wrangler", ".cloudflare", "node_modules"),
            dirs_exist_ok=True,
        )
    elif item.is_file():
        shutil.copy2(item, target)
PYCOPY
else
    log "no --site-dir found; generating minimal /srv/www/index.html"
    cat > "${OVERLAY}/srv/www/index.html" <<'EOF'
<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><title>LexOS Stage 1</title></head>
<body><main><h1>lexkernel-stage1-ok</h1></main></body>
</html>
EOF
fi
printf 'ok\n' > "${OVERLAY}/srv/www/health.txt"

# ---- Optional /usr/bin/lexmail + ldd closure + web/ -------------------------
LEXMAIL_STAGED=0
LEXMAIL_WEB_STAGED=0
if [ "${NO_LEXMAIL}" -eq 0 ] && [ -n "${LEXMAIL_BIN}" ] && [ -f "${LEXMAIL_BIN}" ]; then
    log "staging lexmail from ${LEXMAIL_BIN} -> /usr/bin/lexmail"
    cp -L "${LEXMAIL_BIN}" "${OVERLAY}/usr/bin/lexmail"
    chmod 0755 "${OVERLAY}/usr/bin/lexmail"
    LEXMAIL_STAGED=1

    # Stage web/ assets if present beside the binary.
    LM_WEB="$(dirname -- "${LEXMAIL_BIN}")/web"
    if [ -d "${LM_WEB}" ]; then
        mkdir -p "${OVERLAY}/usr/share/lexmail/web"
        cp -a "${LM_WEB}/." "${OVERLAY}/usr/share/lexmail/web/"
        LEXMAIL_WEB_STAGED=1
        log "staged lexmail web/ -> /usr/share/lexmail/web"
    fi

    # Stage dynamic-library dependencies (e.g. libresolv.so.2, libc.so.6, ld-linux).
    python3 - "${LEXMAIL_BIN}" "${OVERLAY}" <<'PYLDD'
import shutil, subprocess, sys
from pathlib import Path

bin_path = Path(sys.argv[1])
overlay = Path(sys.argv[2])

res = subprocess.run(["ldd", str(bin_path)], capture_output=True, text=True)
out = res.stdout or ""
copied = []
for line in out.splitlines():
    line = line.strip()
    if not line or "linux-vdso" in line:
        continue
    if "not found" in line:
        raise SystemExit(f"unresolved library dependency for {bin_path}: {line}")
    if "=>" in line:
        lib_s = line.split("=>", 1)[1].strip().split(" (", 1)[0].strip()
    elif line.startswith("/"):
        lib_s = line.split(" (", 1)[0].strip()
    else:
        continue
    if not lib_s.startswith("/"):
        continue
    src = Path(lib_s)
    if not src.exists():
        continue
    dst = overlay / lib_s.lstrip("/")
    dst.parent.mkdir(parents=True, exist_ok=True)
    if not dst.exists():
        shutil.copy2(src.resolve(), dst)
        copied.append(lib_s)

# Ensure canonical /lib64/ld-linux-x86-64.so.2 exists for lexinit stageRootCompat().
ld_canon = Path("/lib64/ld-linux-x86-64.so.2")
if ld_canon.exists():
    ld_dst = overlay / "lib64/ld-linux-x86-64.so.2"
    ld_dst.parent.mkdir(parents=True, exist_ok=True)
    if not ld_dst.exists():
        shutil.copy2(ld_canon.resolve(), ld_dst)
        copied.append("/lib64/ld-linux-x86-64.so.2")

print(f"[stage1] staged {len(copied)} lexmail dynamic dep(s): {', '.join(copied) if copied else 'none'}")
PYLDD
else
    log "omitting lexmail"
fi

# ---- /etc/hostname + /etc/lexos.yaml ----------------------------------------
printf 'lexos-stage1\n' > "${OVERLAY}/etc/hostname"

LEXMAIL_YAML=""
if [ "${LEXMAIL_STAGED}" -eq 1 ]; then
    LM_CMD="/usr/bin/lexmail -addr 0.0.0.0:8480 -demo-fixtures -no-open"
    if [ "${LEXMAIL_WEB_STAGED}" -eq 1 ]; then
        LM_CMD="${LM_CMD} -web-dir /usr/share/lexmail/web"
    fi
    LEXMAIL_YAML=$(cat <<EOF
  - name: lexmail
    cmd: ${LM_CMD}
    respawn: true
    qos: interactive
    enabled_in:
      - server
EOF
)
fi

cat > "${OVERLAY}/etc/lexos.yaml" <<EOF
# LexOS Stage 1 Headless Server dogfood configuration
hostname: lexos-stage1
mode: server
network:
  dhcp: true
services:
  - name: lexfsd
    critical: true
    cmd: /usr/bin/lexfsd
    respawn: true
    qos: critical
  - name: httpd
    cmd: /usr/bin/httpd --root /mnt/srv/www 0.0.0.0:8080
    respawn: true
    qos: latency-sla
    enabled_in:
      - server
  - name: lexdb
    cmd: /usr/bin/lexdb /mnt/var/lib/lexdb 0.0.0.0:5432
    respawn: true
    qos: critical
    enabled_in:
      - server
${LEXMAIL_YAML}
EOF

# ---- Build image via build_lexos_image.sh -----------------------------------
BUILD_ARGS=(
    --mode server
    --size "${SIZE}"
    --out "${OUT_IMG}"
    --rootfs-dir "${OVERLAY}"
)
[ -n "${KERNEL_ELF}" ] && BUILD_ARGS+=(--kernel-elf "${KERNEL_ELF}")
[ -n "${LEXFSD_ELF}" ] && BUILD_ARGS+=(--lexfsd-elf "${LEXFSD_ELF}")
[ -n "${LEXINIT_ELF}" ] && BUILD_ARGS+=(--lexinit-elf "${LEXINIT_ELF}")

log "building Stage 1 dogfood image (${SIZE}) -> ${OUT_IMG}"
bash "${SCRIPT_DIR}/build_lexos_image.sh" "${BUILD_ARGS[@]}"

if [ "${RUN_CHECK}" -eq 1 ]; then
    log "running build_lexos_image.sh --check on ${OUT_IMG}"
    bash "${SCRIPT_DIR}/build_lexos_image.sh" --check --out "${OUT_IMG}"
fi

log "PASS: Stage 1 dogfood image ready at ${OUT_IMG} (lexmail=${LEXMAIL_STAGED})"
