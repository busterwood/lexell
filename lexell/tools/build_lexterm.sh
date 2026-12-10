#!/bin/sh
# Build the phase-0 lexterm binary. Run from anywhere.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$root"
if [ ! -x ./lexell/compiler/out/lxlc ]; then
    ./lexell/compiler/build.sh
fi
mkdir -p lexell/cmd/out
exec ./lexell/compiler/out/lxlc lexell/cmd/lexterm.lxl -O -o lexell/cmd/out/lexterm
