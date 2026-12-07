## cut -c single
printf 'abcdef\nghijkl\n' > f; bb cut -c 2 f; bb cut -c2 f
## cut -c ranges
printf 'abcdefghij\n' > f; bb cut -c 2-4 f; bb cut -c 7- f; bb cut -c -3 f; bb cut -c 1,3,5 f; bb cut -c 8-20 f
## cut -c overlapping and unsorted lists
printf 'abcdefghij\n' > f; bb cut -c 5-7,2-6 f; bb cut -c 7,3,1 f; bb cut -c 3-5,3-5 f; bb cut -c 1-3,1-2 f; bb cut -c 1-2,1-3 f
## cut -b same as -c
printf 'h\303\251llo\n' > f; bb cut -b 2 f | od -c; bb cut -b 1-3 f | od -c; bb cut -c 2 f | od -c
## cut --output-delimiter on chars
printf 'abcdefghij\n' > f; bb cut -c 1-2,5-6 -O: f; bb cut -c 1-2,3-4 -O: f; bb cut -c 1,3,5 --output-delimiter=-- f; bb cut -c 1-3,5 --output-delimiter= f
## cut -O with fields
printf 'a:b:c:d:e\n' > f; bb cut -d: -f 1,3-4 -O, f; bb cut -d: -f 1,3-4 -O '' f; bb cut -d: -f1-3 --output-delimiter=XY f
## cut -f default tab delimiter
printf 'a\tb\tc\nd\te\n' > f; bb cut -f 2 f; bb cut -f 1,3 f; bb cut -f 2- f; bb cut -f -2 f
## cut -f with -d
printf 'a:b:c\nd:e:f\n' > f; bb cut -d: -f 2 f; bb cut -d : -f 1,3 f; bb cut -d: -f 2-3 f
## cut -f lines without delimiter print whole
printf 'abc\na:b\n\nx:y:z\n' > f; bb cut -d: -f 2 f; echo "rc=$?"
## cut -s suppresses lines without delimiter
printf 'abc\na:b\n\nx:y:z\n' > f; bb cut -s -d: -f 2 f; bb cut -sd: -f1 f
## cut -f beyond number of fields
printf 'a:b\n' > f; bb cut -d: -f 3 f | od -c; bb cut -d: -f 2-5 f; bb cut -d: -f 1,3 f; bb cut -d: -f 3,1 f
## cut -f1,3 on line with 2 fields and trailing delimiter
printf '1.2\n1.2.\n.1\n..\n' > f; bb cut -d. -f1,3 f; bb cut -d. -f2 f; bb cut -d. -f3 f
## cut -f empty fields
printf ':a::b:\n' > f; bb cut -d: -f 1 f; bb cut -d: -f 2 f; bb cut -d: -f 3 f; bb cut -d: -f 1-3 f; bb cut -d: -f 5 f; bb cut -d: -f 6 f
## cut -f ranges overlap
printf 'a:b:c:d:e:f\n' > f; bb cut -d: -f 1-3,2-5 f; bb cut -d: -f 4,2 f; bb cut -d: -f 2-3,2-3 f; bb cut -d: -f 1-3,1-2 f
## cut -D keeps order
printf 'a:b:c:d\n' > f; bb cut -D -d: -f 3,1 f; bb cut -D -d: -f 4,2,2 f; bb cut -D -d: -f 3,1,9 f
## cut -f with -D and missing fields
printf '1 2\n' > f; bb cut -D -d' ' -f 1,3,2 f; bb cut -D -d' ' -f 3 f
## cut no final newline
printf 'a:b' > f; bb cut -d: -f 2 f | od -c; printf 'abc' | bb cut -c 2 | od -c
## cut empty file
: > f; bb cut -c 1 f; bb cut -f 1 f; echo "rc=$?"
## cut blank lines
printf '\n\n' > f; bb cut -c 1 f | od -c; bb cut -f 1 f | od -c; bb cut -sf 1 f | od -c
## cut stdin
printf 'a:b\n' | bb cut -d: -f 2; printf 'a:b\n' | bb cut -d: -f 2 -
## cut several files
printf 'a:b\n' > a; printf 'c:d\n' > b; bb cut -d: -f 2 a b
## cut missing file
printf 'a:b\n' > a; bb cut -d: -f 1 nofile a; echo "rc=$?"
## cut directory operand
mkdir d; bb cut -c 1 d; echo "rc=$?"
## cut no list
bb cut; echo "rc=$?"; printf 'x\n' | bb cut -d:; echo "rc=$?"
## cut -b -c -f exclusive
bb cut -b1 -c2; echo "rc=$?"; bb cut -c1 -f2; echo "rc=$?"
## cut -s requires -f
bb cut -s -c 1; echo "rc=$?"
## cut -d requires -f
bb cut -d: -c 1; echo "rc=$?"
## cut bad ranges
printf 'abc\n' > f; bb cut -c 0 f; echo "rc=$?"; bb cut -c 3-1 f; echo "rc=$?"; bb cut -c 0-2 f; echo "rc=$?"; bb cut -c x f; echo "rc=$?"; bb cut -c 1-x f; echo "rc=$?"
## cut empty list
printf 'abc\n' > f; bb cut -c '' f; echo "rc=$?"; bb cut -c - f; echo "rc=$?"; bb cut -c , f; echo "rc=$?"; bb cut -c 1, f; echo "rc=$?"
## cut list with big numbers
printf 'abc\n' > f; bb cut -c 2147483647 f; echo "rc=$?"; bb cut -c 2147483648 f; echo "rc=$?"; bb cut -c 1-2147483647 f; echo "rc=$?"
## cut -n accepted
printf 'abc\n' > f; bb cut -n -b 2 f
## cut bad option
bb cut -x; echo "rc=$?"
## cut --help
bb cut --help; echo "rc=$?"
## cut --output-delimiter forms
printf 'a:b:c\n' > f; bb cut -d: -f1,3 --output-delimiter=@ f; bb cut -d: -f1,3 --output-delimiter @ f; bb cut -d: -f1,3 --output-d=@ f; bb cut -d: -f1,3 --out @ f
## cut -d newline cuts lines
printf 'l1\nl2\nl3\nl4\n' > f; bb cut -d '
' -f 2 f; bb cut -d '
' -f 1,3 f; bb cut -d '
' -f 2- f; bb cut -d '
' -f 2-3 -O , f
## cut -d newline with output delimiter
printf 'l1\nl2\nl3\nl4\n' > f; bb cut -d '
' -f 1,3 -O ^ f | od -c
## cut -d newline beyond end
printf 'l1\nl2\n' > f; bb cut -d '
' -f 5 f | od -c; bb cut -d '
' -f 1,9 f
## cut -d empty delimiter
printf 'a:b\n' > f; bb cut -d '' -f 1 f | od -c; bb cut -d '' -f 2 f | od -c
## cut -d multi-char uses first char only
printf 'a:b;c\n' > f; bb cut -d ':;' -f 2 f
## cut -d space and tab delimiters
printf 'a b  c\n' > f; bb cut -d ' ' -f 1,3 f | od -c; bb cut -d ' ' -f 2 f | od -c
## cut -d with regex chars is literal
printf 'a.b*c\n' > f; bb cut -d. -f 2 f; bb cut -d'*' -f 1 f; bb cut -d'\' -f1 f
## cut -F regex fields
printf 'a  b   c\nd e\n' > f; bb cut -F 2 f; bb cut -F 1,3 f; bb cut -F 2- f
## cut -F with delimiter regex
printf 'a1b22c333d\n' > f; bb cut -d '[0-9]+' -F 2 f; bb cut -d '[0-9]+' -F 1-3 f; bb cut -d '[0-9]+' -F 2,4 f
## cut -F -O
printf 'a1b22c333d\n' > f; bb cut -d '[0-9]+' -F 1,3 -O: f; bb cut -d '[0-9]+' -F 2-3 -O: f
## cut -F preserves intermediate delimiters in ranges
printf '1 2  3  4  5  6  7\n' > f; bb cut -F 2,4-6,7 -O: f
## cut -F empty matches
printf 'no at sign\n' > f; bb cut -d'@*' -F 1- f
## cut -F with -s
printf 'abc\na b\n' > f; bb cut -sF 1 f; bb cut -F 1 f
## cut -F bad regex
printf 'abc\n' > f; bb cut -d '(' -F 1 f; echo "rc=$?"
## cut -F leading delimiter
printf '  a b\n' > f; bb cut -F 1 f | od -c; bb cut -F 2 f | od -c; bb cut -F 3 f | od -c
## cut -F with -D
printf 'a b c\n' > f; bb cut -D -F 3,1 f; bb cut -D -F 1,3,2 f
## cut -F -b conflicts
bb cut -F 1 -b 2; echo "rc=$?"
## cut binary and NUL bytes
printf 'a\000b\nc:d\000e\n' > f; bb cut -c 1-3 f | od -c; bb cut -d: -f 2 f | od -c
## cut CRLF
printf 'a:b\r\nc:d\r\n' > f; bb cut -d: -f 2 f | od -c
## cut long line
printf '%0100000d:x\n' 1 > f; bb cut -d: -f 2 f; bb cut -c 99999-100001 f; bb cut -c 100002- f | od -c
## cut many ranges
printf '0123456789\n' > f; bb cut -c 1,2,3,4,5,6,7,8,9,10 f; bb cut -c 10,9,8,7,6,5,4,3,2,1 f; bb cut -c 1-3,5-7,9- f
## cut -f same field repeated
printf 'a:b:c\n' > f; bb cut -d: -f 2,2,2 f
## cut options order -d after -f
printf 'a:b:c\n' > f; bb cut -f 2 -d: f; bb cut -f2 -d: f; bb cut -d: -f2 -- f
## cut -- operands
printf 'a:b:c\n' > ./-x; bb cut -d: -f 2 -- -x
## cut to /dev/full
printf 'a:b:c\n' > f; bb cut -d: -f 2 f > /dev/full; echo "rc=$?"
## cut -f with trailing delimiter at end of range
printf 'a:b:c:\n' > f; bb cut -d: -f 3 f; bb cut -d: -f 4 f | od -c; bb cut -d: -f 3- f
## cut stdin position after reading
printf 'a:b\nc:d\n' > f; (bb cut -d: -f 1; bb cut -d: -f 1) < f
