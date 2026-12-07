## cat a file
printf 'a\tb\n\nlast' > f; bb cat f
## cat stdin with -
printf 'x\ny\n' | bb cat - 
## cat no operands reads stdin
printf 'in\n' | bb cat
## cat -n across two files continues numbering
printf 'a\n\nb\n' > f; printf 'c\nd' > g; bb cat -n f g
## cat -b skips empty lines
printf 'a\n\n\nb\n' > f; bb cat -b f
## cat -A shows controls, high bytes, tabs and ends
printf 'a\tb\x01\x7f\xff\xc3\n\r\n' > f; bb cat -A f
## cat -v alone
printf '\x00\x1b[1m\x80x\n' > f; bb cat -v f
## cat -e and -t
printf 'a\tb\n' > f; bb cat -e f; bb cat -t f
## cat -vn numbers in catv mode
printf 'a\n\nb\n' > f; bb cat -vn f; bb cat -vb f
## cat missing file continues and fails
printf 'ok\n' > f; bb cat nofile f; echo "rc=$?"
## cat directory operand
mkdir d; bb cat d; echo "rc=$?"
## cat unknown option
bb cat -x; echo "rc=$?"
## cat --help
bb cat --help; echo "rc=$?"
## cat -u is accepted
printf 'u\n' | bb cat -u
## cat large file
seq 1 200000 > f; bb cat f | md5sum
## cat to a closed pipe
seq 1 100000 > f; bb cat f | head -1
## cat -- then a dash-named file
printf 'dash\n' > ./-n; bb cat -- -n
