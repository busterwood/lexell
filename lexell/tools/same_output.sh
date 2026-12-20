#!/bin/sh
# Checks that a change to the compiler's source keeps its behaviour: builds a compiler from the
# source as it now stands (compiler/out/lxlc), then compiles every program with both and compares
# what they produce. Prints the programs that differ; nothing means the same output everywhere.
# Exits 1 on a difference.
#
#     lexell/tools/same_output.sh             C mode (the default): compare the C each compiler
#                                             emits (--emit-c). Nothing is built or run.
#     lexell/tools/same_output.sh --native    native mode: build each program natively (--native -O)
#                                             with both and cmp the executables byte for byte.
#
# OLD and NEW name the two compilers: OLD defaults to compiler/out/lxlc; NEW defaults to a compiler
# built from the source as it now stands (with OLD). Set both to compare two ready-made compilers.
# P sets the parallel compiles (default 4).
set -e
D=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export LXL_LIB="$D/lib" T
cd "$D"

native=0
case "${1:-}" in
    '') ;;
    --native) native=1 ;;
    *) echo "usage: $0 [--native]" >&2; exit 2 ;;
esac

OLD="${OLD:-$D/compiler/out/lxlc}"
[ -x "$OLD" ] || { echo "same_output.sh: OLD compiler missing or not executable: $OLD" >&2; exit 1; }
NEW="${NEW:-}"
if [ -z "$NEW" ]; then
    "$OLD" compiler/main.lxl --native -o "$T/new" || { echo "the edited compiler does not build" >&2; exit 1; }
    NEW="$T/new"
fi
[ -x "$NEW" ] || { echo "same_output.sh: NEW compiler missing or not executable: $NEW" >&2; exit 1; }
export OLD NEW

{ echo compiler/main.lxl
  find tests cmd lib/tests lib/examples bench redteam design/experiments -name '*.lxl' |
      grep -v -e '^tests/error' -e '^lib/tests/error' | xargs grep -l '^fn main'
} > "$T/progs"

if [ "$native" -eq 0 ]; then
    xargs -P "${P:-4}" -I{} sh -c '
        a=$("$OLD" "{}" --emit-c 2>&1 | md5sum)
        b=$("$NEW" "{}" --emit-c 2>&1 | md5sum)
        [ "$a" = "$b" ] || echo "DIFF {}"' < "$T/progs" > "$T/out"
else
    xargs -P "${P:-4}" -I{} sh -c '
        p="$1"
        d=$(mktemp -d "$T/prog.XXXXXX") || { echo "DIFF $p"; exit 1; }
        "$OLD" "$p" --native -O -o "$d/a" >"$d/a.out" 2>&1; a_rc=$?
        "$NEW" "$p" --native -O -o "$d/b" >"$d/b.out" 2>&1; b_rc=$?
        if [ "$a_rc" -eq 0 ] && [ "$b_rc" -eq 0 ]; then
            cmp -s "$d/a" "$d/b" || echo "DIFF $p"
        elif [ "$a_rc" -ne 0 ] && [ "$b_rc" -ne 0 ]; then
            # both rejected: same exit status and combined output; a crash (>=128) is a diff
            { [ "$a_rc" -lt 128 ] && [ "$b_rc" -lt 128 ] &&
              [ "$a_rc" -eq "$b_rc" ] && cmp -s "$d/a.out" "$d/b.out"; } || echo "DIFF $p"
        else
            echo "DIFF $p"
        fi
        rm -rf "$d"
    ' _ {} < "$T/progs" > "$T/out"
fi
sort "$T/out"
[ ! -s "$T/out" ]
