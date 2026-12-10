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
    if ! SDL_VIDEODRIVER=$driver timeout 15 ./lexell/cmd/out/lexterm \
        --smoke 120 --dump -e /bin/sh -c "printf 'lexterm %s\n' $driver; sleep 10"; then
        echo "$driver: failed"
        status=1
    fi
done
exit $status
