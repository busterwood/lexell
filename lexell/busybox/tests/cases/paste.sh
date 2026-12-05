## paste two files
printf '1\n2\n3\n' > a; printf 'a\nb\nc\n' > b; bb paste a b
## paste three files
printf '1\n2\n' > a; printf 'a\nb\n' > b; printf 'x\ny\n' > c; bb paste a b c
## paste uneven lengths
printf '1\n2\n3\n' > a; printf 'a\n' > b; bb paste a b | od -c; bb paste b a | od -c
## paste -d delimiter
printf '1\n2\n' > a; printf 'a\nb\n' > b; printf 'x\ny\n' > c; bb paste -d: a b c; bb paste -d: a b; bb paste -d '' a b; echo "rc=$?"
## paste -d list cycles
printf '1\n2\n' > a; printf 'a\nb\n' > b; printf 'x\ny\n' > c; printf 'p\nq\n' > d; bb paste -d ':,' a b c d; bb paste -d ',' a b c d; bb paste -d ',;|' a b
## paste -d escapes
printf '1\n2\n' > a; printf 'a\nb\n' > b; bb paste -d '\t' a b; bb paste -d '\n' a b; bb paste -d '\\' a b; bb paste -d '\q' a b; bb paste -d 'x\' a b
## paste -d with NUL delimiter
printf '1\n2\n' > a; printf 'a\nb\n' > b; printf 'x\ny\n' > c; bb paste -d '\0' a b | od -c; bb paste -d ':\0' a b c | od -c; bb paste -d '\t\0\t' a b c | od -c
## paste -d empty is an error
printf '1\n' > a; bb paste -d '' a; echo "rc=$?"
## paste -s serial
printf '1\n2\n3\n' > a; printf 'a\nb\n' > b; bb paste -s a b
## paste -s with delimiters
printf '1\n2\n3\n4\n' > a; printf 'a\nb\n' > b; bb paste -s -d: a b; bb paste -sd ',;' a b; bb paste -d '\n' -s a
## paste -s single line and empty file
printf '1\n' > a; : > b; bb paste -s a b | od -c
## paste -s no final newline
printf '1\n2' > a; bb paste -s a | od -c; bb paste a a | od -c
## paste stdin
printf '1\n2\n3\n4\n' | bb paste - -; printf '1\n2\n3\n4\n5\n' | bb paste - - -; printf '1\n2\n3\n' | bb paste
## paste stdin with file
printf 'x\ny\n' > a; printf '1\n2\n' | bb paste a -; printf '1\n2\n' | bb paste - a
## paste -s stdin
printf '1\n2\n3\n' | bb paste -s; printf '1\n2\n3\n' | bb paste -s -d, -
## paste -s serial stdin twice
printf '1\n2\n3\n' | bb paste -s - -
## paste empty lines
printf '\n\n' > a; printf 'x\n\ny\n' > b; bb paste a b | od -c
## paste empty files
: > a; : > b; bb paste a b; echo "rc=$?"; bb paste a; echo "rc=$?"
## paste missing file
printf '1\n' > a; bb paste a nofile; echo "rc=$?"; bb paste nofile a; echo "rc=$?"; bb paste -s nofile; echo "rc=$?"
## paste directory operand
mkdir d; printf '1\n' > a; bb paste a d; echo "rc=$?"
## paste the same file twice
printf '1\n2\n' > a; bb paste a a a
## paste bad option
bb paste -x; echo "rc=$?"
## paste -d without argument
bb paste -d; echo "rc=$?"
## paste --help
bb paste --help; echo "rc=$?"
## paste -- operands
printf '1\n' > ./-s; bb paste -- -s -s
## paste NUL bytes in input
printf 'a\000b\nc\n' > a; printf 'x\ny\nz\n' > b; bb paste a b | od -c
## paste CRLF
printf 'a\r\nb\r\n' > a; printf '1\r\n2\r\n' > b; bb paste a b | od -c
## paste long lines
printf '%0100000d\n' 1 > a; printf '%0100000d\n' 2 > b; bb paste a b | wc -c
## paste many files
seq 1 3 > a; for i in 1 2 3 4 5 6 7 8; do cp a f$i; done; bb paste f1 f2 f3 f4 f5 f6 f7 f8
## paste -s many delimiters short
printf '1\n2\n3\n4\n5\n' > a; bb paste -s -d '+-' a
## paste to /dev/full
printf '1\n' > a; bb paste a a > /dev/full; echo "rc=$?"
## paste -sd with newline delimiter list
printf '1\n2\n3\n' > a; bb paste -sd '\n,' a | od -c
