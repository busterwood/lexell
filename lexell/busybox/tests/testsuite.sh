#!/bin/bash
# Runs BusyBox's own testsuite (testsuite/*.tests and the old-style
# directories) against the Lexell port.
#
#     busybox/tests/testsuite.sh BINARY [-v] [APPLET...]
#
# BINARY is the port's busybox. The testsuite and .config come from the
# reference tree ($BB_REF, default ~/Work/ref/busybox-dl/busybox), copied
# into a scratch directory so the reference stays clean. Only the applets
# the port lists (busybox --list) are run unless APPLETs are named.
# Run inside a memory-capped systemd scope (see memcap_scope in difftest.py).
if [ "${BB_MEMCAP:-}" != 0 ] && [ "${BB_MEMCAP:-}" != scoped ] && command -v systemd-run >/dev/null; then
    BB_MEMCAP=scoped exec systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=2G -p CPUWeight=20 nice -n 10 "$0" "$@"
fi
set -u
REF=${BB_REF:-$HOME/Work/ref/busybox-dl/busybox}
BIN=$(readlink -f "${1:?usage: testsuite.sh BINARY [-v] [APPLET...]}")
shift
work=$(mktemp -d "${TMPDIR:-/tmp}/bbts.XXXXXX")
trap 'rm -rf "$work"' EXIT
cp "$BIN" "$work/busybox"
cp "$REF/.config" "$work/.config"
cp -r "$REF/testsuite" "$work/testsuite"
ulimit -v 33554432  # a runaway fails instead of filling RAM and swap (systemd-oomd)
cd "$work/testsuite" && bindir="$work" ./runtest "$@"
