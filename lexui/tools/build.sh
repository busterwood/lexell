#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$root"
if [ ! -x ./lexell/compiler/out/lxlc ]; then
    ./lexell/compiler/build.sh
fi
mkdir -p lexui/out
./lexell/compiler/out/lxlc -L lexui/host/plat_linux lexui/host/main.lxl -O -o lexui/out/lexui-host
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/host/main.lxl -O -o lexui/out/lexui-host-headless
./lexell/compiler/out/lxlc -L lexui/host/plat_win64 lexui/host/main.lxl --target win64 -O -o lexui/out/lexui-host.exe
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/phase1_grid_headless.lxl -O -o lexui/out/phase1_grid_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/phase2_layout_headless.lxl -O -o lexui/out/phase2_layout_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_headless lexui/tests/phase2_mux_headless.lxl -O -o lexui/out/phase2_mux_headless
./lexell/compiler/out/lxlc -L lexui/host/plat_win64 lexui/tests/phase3_win64_smoke.lxl --target win64 -O -o lexui/out/phase3_win64_smoke.exe
