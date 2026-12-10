#!/bin/sh
# Install the xterm-lexterm entry into the user's terminfo directory.
# Then run lexterm with LEXTERM_TERM=xterm-lexterm (or set it in config later).
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tic -x -o "${TERMINFO:-$HOME/.terminfo}" "$root/lexell/tools/lexterm.terminfo"
echo "installed xterm-lexterm in ${TERMINFO:-$HOME/.terminfo}"
