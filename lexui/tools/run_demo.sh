#!/bin/sh
# Launch lexui-host paired with a LEXUI demo app over an isolated Unix socket.
# Usage: lexui/tools/run_demo.sh [workbench|htop|lxa|phase5|phase4] [--inspector] [--x11] [--ctrl] [-- app-args...]
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$root"

usage() {
    cat <<'EOF'
Usage: lexui/tools/run_demo.sh [DEMO] [OPTIONS] [-- APP_ARGS...]

Demos:
  workbench   Flagship LEXUI Workbench (default)
  htop        Native GUI Linux process & CPU/Mem monitor (lexui_htop)
  lxa         Native GUI Lexell Coding Agent (lexui_lxa)
  phase5      Phase 5 1M-row virtual table + overlays demo
  phase4      Phase 4 interactive IPC + 1080p SHM demo

Options:
  --inspector Start workbench with the secondary OS Inspector window open
  --x11       Force X11/XWayland video driver on Linux
  --light     Start host in Nordic Paper Light theme
  --dark      Start host in Obsidian Dark theme
  --theme T   Start host with named theme (cupertino, weissach, gaydon, ingolstadt, atelier, wetzlar, ...)
  --ctrl      Also expose a control socket and print the lexui-ctl inspect command
  --rebuild   Rebuild binaries via lexui/tools/build.sh before launching
  -h, --help  Show this help
EOF
}

demo="workbench"
rebuild=0
host_flags="--no-pty"
app_flags=""
use_ctrl=0

while [ $# -gt 0 ]; do
    case "$1" in
        workbench|htop|lxa|phase5|phase4)
            demo="$1"
            shift
            ;;
        --inspector)
            app_flags="$app_flags --inspector"
            shift
            ;;
        --x11)
            host_flags="$host_flags --x11"
            shift
            ;;
        --light)
            host_flags="$host_flags --theme light"
            shift
            ;;
        --dark)
            host_flags="$host_flags --theme dark"
            shift
            ;;
        --theme)
            if [ $# -lt 2 ]; then
                echo "--theme requires a value" >&2
                exit 2
            fi
            host_flags="$host_flags --theme $2"
            shift 2
            ;;
        --ctrl)
            use_ctrl=1
            shift
            ;;
        --rebuild)
            rebuild=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --)
            shift
            while [ $# -gt 0 ]; do
                app_flags="$app_flags $1"
                shift
            done
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

case "$demo" in
    workbench) app_bin="$root/lexui/out/lexui_workbench" ;;
    htop)      app_bin="$root/lexui/out/lexui_htop" ;;
    lxa)       app_bin="$root/lexui/out/lexui_lxa" ;;
    phase5)    app_bin="$root/lexui/out/phase5_live_app" ;;
    phase4)    app_bin="$root/lexui/out/phase4_live_client" ;;
esac
host_bin="$root/lexui/out/lexui-host"

if [ "$rebuild" -eq 1 ] || [ ! -x "$host_bin" ] || [ ! -x "$app_bin" ]; then
    ./lexui/tools/build.sh
fi

tdir=$(mktemp -d "${TMPDIR:-/tmp}/lexui-demo.XXXXXX")
app_sock="$tdir/app.sock"
ctrl_sock="$tdir/ctrl.sock"
host_pid=""
app_pid=""

cleanup() {
    if [ -n "$app_pid" ]; then kill "$app_pid" 2>/dev/null || true; fi
    if [ -n "$host_pid" ]; then kill "$host_pid" 2>/dev/null || true; fi
    rm -rf "$tdir"
}
trap cleanup EXIT INT TERM

if [ "$use_ctrl" -eq 1 ]; then
    # shellcheck disable=SC2086
    "$host_bin" $host_flags --socket "$app_sock" --control-socket "$ctrl_sock" &
else
    # shellcheck disable=SC2086
    "$host_bin" $host_flags --socket "$app_sock" &
fi
host_pid=$!

ready=0
i=0
while [ "$i" -lt 100 ]; do
    if ! kill -0 "$host_pid" 2>/dev/null; then
        echo "lexui-host exited during startup" >&2
        exit 1
    fi
    if [ -S "$app_sock" ] && { [ "$use_ctrl" -eq 0 ] || [ -S "$ctrl_sock" ]; }; then
        ready=1
        break
    fi
    sleep 0.05
    i=$((i + 1))
done

if [ "$ready" -ne 1 ]; then
    echo "Timed out waiting for lexui-host socket at $app_sock" >&2
    exit 1
fi

if [ "$use_ctrl" -eq 1 ]; then
    echo "Control socket ready: $root/lexui/out/lexui-ctl --socket $ctrl_sock inspect"
fi

# shellcheck disable=SC2086
"$app_bin" --socket "$app_sock" $app_flags &
app_pid=$!

wait "$app_pid" || true
