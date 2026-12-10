#!/bin/sh
# Build and install lexterm for the current user:
#   ~/.local/bin/lexterm, the xterm-lexterm terminfo entry, a desktop file and
#   an example config (only when one does not exist). PREFIX overrides the
#   install root; TERMINFO overrides the terminfo directory.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
prefix=${PREFIX:-$HOME/.local}
bindir=$prefix/bin
appdir=$prefix/share/applications
confdir=${XDG_CONFIG_HOME:-$HOME/.config}/lexterm
"$root/lexell/tools/build_lexterm.sh"
mkdir -p "$bindir" "$appdir" "$confdir"
install -m 755 "$root/lexell/cmd/out/lexterm" "$bindir/lexterm"
install -m 644 "$root/lexell/tools/lexterm.desktop" "$appdir/lexterm.desktop"
tic -x -o "${TERMINFO:-$HOME/.terminfo}" "$root/lexell/tools/lexterm.terminfo"
if [ ! -e "$confdir/config.yaml" ]; then
    install -m 644 "$root/lexell/tools/lexterm.example.yaml" "$confdir/config.yaml"
    echo "installed example config at $confdir/config.yaml"
fi
echo "installed $bindir/lexterm"
echo "terminfo: xterm-lexterm (set LEXTERM_TERM=xterm-lexterm to use it)"
