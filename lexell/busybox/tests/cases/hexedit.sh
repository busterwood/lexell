## hexedit quits on ctrl-x from a pipe
printf 'hello\n' > f; printf '\030' | LINES=5 bb hexedit f | od -c | head -20; echo "rc=$?"
## hexedit edits from a pipe
printf 'hello\n' > f; printf '4142\030' | LINES=5 bb hexedit f >/dev/null; od -c f
## hexedit edits the second nibble
printf 'hello\n' > f; printf '4\030' | LINES=5 bb hexedit f >/dev/null; od -An -tx1 f
## hexedit extends the file
printf 'ab' > f; printf '\033[C\033[C\033[C\033[C4142\030' | LINES=5 bb hexedit f >/dev/null; od -An -tx1 f
## hexedit moves down and edits
seq 1 30 > f; printf '\033[B\033[B41\030' | LINES=6 bb hexedit f | od -c | tail -5; od -An -tx1 f | sed -n 3p
## hexedit page down output
seq 1 300 > f; printf '\033[6~\030' | LINES=6 bb hexedit f | od -c | tail -6
## hexedit goto
seq 1 2000 > f; printf '\n0x800\n\030' | LINES=4 bb hexedit f 2>/dev/null | od -c | tail -4
## hexedit missing file
bb hexedit nonexistent; echo "rc=$?"
## hexedit no arguments
bb hexedit; echo "rc=$?"
## hexedit two arguments
: > a; : > b; bb hexedit a b; echo "rc=$?"
## hexedit empty file
: > f; printf '\030' | LINES=3 bb hexedit f | od -c | head
## hexedit empty file edit
: > f; printf '41\030' | LINES=3 bb hexedit f >/dev/null; od -c f
## hexedit directory
mkdir d; bb hexedit d </dev/null | head -c 0; echo "rc=$?"
## hexedit end of input exits
printf 'x' > f; : | LINES=3 bb hexedit f | od -c | head -3
## hexedit unknown keys ignored
printf 'x' > f; printf 'zq%%\030' | LINES=3 bb hexedit f >/dev/null; od -c f
## hexedit arrow wrap
seq 1 40 > f; printf '\033[C\033[C\033[C\033[C\033[C\033[C\033[D\030' | LINES=4 bb hexedit f | od -c | tail -3
