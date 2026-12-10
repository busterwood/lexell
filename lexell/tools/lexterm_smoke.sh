#!/bin/sh
# Build lexterm and run a tiny shell under the Wayland and X11 SDL drivers.
# X11 here may be XWayland; run it on a bare Xorg session too. Each driver is
# tried independently, so an X11-only machine still tests its driver.
set -u
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$root"
./lexell/tools/build_lexterm.sh || exit 1
status=0
for driver in wayland x11; do
    echo "== $driver"
    # A short smoke run reaches its dump before the child exits; 120 frames is
    # too long on some X11 servers, where swap blocks and the child is gone.
    out=$(SDL_VIDEODRIVER=$driver timeout 20 "$root/lexell/cmd/out/lexterm" \
        --smoke 80 --dump -e /bin/sh -c "sleep 1; printf 'lexterm %s\n' $driver; sleep 30" 2>&1)
    rc=$?
    printf '%s\n' "$out"
    if [ "$rc" -ne 0 ]; then
        echo "$driver: failed (exit $rc)"
        status=1
    elif ! printf '%s' "$out" | grep -q "lexterm $driver"; then
        echo "$driver: dump did not contain the shell marker"
        status=1
    fi
done
exit $status
