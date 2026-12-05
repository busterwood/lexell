## nl default numbers nonempty lines
printf 'a\n\nb\n\n\nc\n' > f; bb nl f
## nl -b a all lines
printf 'a\n\nb\n' > f; bb nl -b a f; bb nl -ba f; bb nl --body-numbering=a f
## nl -b t and -b n
printf 'a\n\nb\n' > f; bb nl -b t f; bb nl -b n f | od -c; bb nl -bnone f | od -c
## nl -b other style letters
printf 'a\n\nb\n' > f; bb nl -b pRE f | od -c; bb nl -b '' f | od -c
## nl -w width
printf 'a\nb\n' > f; bb nl -w 3 f; bb nl -w3 f; bb nl -w 10 f; bb nl -w 0 f; bb nl --number-width=2 f
## nl -s separator
printf 'a\nb\n' > f; bb nl -s: f; bb nl -s ' - ' f; bb nl -s '' f; bb nl --number-separator=XY f
## nl -s with empty lines uses blanks of right size
printf 'a\n\nb\n' > f; bb nl -s ': ' -w 3 f | od -c
## nl -v start number
printf 'a\nb\nc\n' > f; bb nl -v 10 f; bb nl -v0 f; bb nl --starting-line-number=5 f
## nl -i increment
printf 'a\nb\nc\n' > f; bb nl -i 5 f; bb nl -i0 f; bb nl --line-increment=2 f; bb nl -v 3 -i 3 f
## nl -v big
printf 'a\nb\nc\n' > f; bb nl -v 4294967295 f; bb nl -v 2147483647 f
## nl -p accepted
printf 'a\nb\n' > f; bb nl -p f; bb nl --no-renumber f
## nl several files continue numbering
printf 'a\nb\n' > f; printf 'c\nd\n' > g; bb nl f g
## nl stdin
printf 'a\nb\n' | bb nl; printf 'a\nb\n' | bb nl -
## nl no final newline
printf 'a\nb' | bb nl | od -c
## nl empty file
: > f; bb nl f; echo "rc=$?"
## nl missing file
printf 'a\n' > f; bb nl nofile f; echo "rc=$?"
## nl directory
mkdir d; bb nl d; echo "rc=$?"
## nl bad numbers
bb nl -w -1 </dev/null; echo "rc=$?"; bb nl -w x </dev/null; echo "rc=$?"; bb nl -v -1 </dev/null; echo "rc=$?"; bb nl -i x </dev/null; echo "rc=$?"; bb nl -w 99999999999 </dev/null; echo "rc=$?"
## nl bad option
bb nl -x; echo "rc=$?"
## nl --help
bb nl --help; echo "rc=$?"
## nl long abbreviations
printf 'a\n' > f; bb nl --body=a f; bb nl --line=3 f; bb nl --number-w=3 f; bb nl --starting-line=3 f
## nl number overflow wraps at 32 bits
printf 'a\nb\nc\n' > f; bb nl -v 4294967294 f
## nl long lines
printf '%0100000d\n' 1 > f; bb nl f | wc -c
## nl wide numbers
seq 1 1000000 | tail -n 3 | bb nl -v 999998
## nl NUL bytes
printf 'a\000b\nc\n' | bb nl | od -c
## nl -- operand
printf 'a\n' > ./-p; bb nl -- -p
## nl to /dev/full
printf 'a\n' > f; bb nl f > /dev/full; echo "rc=$?"
## nl options after operands
printf 'a\n' > f; bb nl f -b a; echo "rc=$?"
## nl -s with escapes literal
printf 'a\n' > f; bb nl -s '\t' f
## nl large input
seq 1 100000 | bb nl | md5sum
