## comm three columns
printf 'a\nb\nc\nd\n' > a; printf 'b\nc\ne\nf\n' > b; bb comm a b
## comm -1 -2 -3
printf 'a\nb\nc\nd\n' > a; printf 'b\nc\ne\nf\n' > b; bb comm -1 a b; bb comm -2 a b; bb comm -3 a b
## comm combined suppression
printf 'a\nb\nc\nd\n' > a; printf 'b\nc\ne\nf\n' > b; bb comm -12 a b; bb comm -13 a b; bb comm -23 a b; bb comm -123 a b | od -c
## comm separate options
printf 'a\nb\n' > a; printf 'b\nc\n' > b; bb comm -1 -2 a b; bb comm -2 -3 a b
## comm identical files
printf 'a\nb\n' > a; cp a b; bb comm a b; bb comm -12 a b
## comm disjoint
printf 'a\nb\n' > a; printf 'c\nd\n' > b; bb comm a b; bb comm b a
## comm first file empty
: > a; printf 'x\ny\n' > b; bb comm a b; bb comm b a; bb comm -1 a b; bb comm -2 b a
## comm both empty
: > a; : > b; bb comm a b; echo "rc=$?"
## comm stdin as first
printf 'a\nb\n' > a; printf 'b\nc\n' | bb comm a -; printf 'a\nb\n' | bb comm - a
## comm stdin both is shared
printf 'a\nb\nc\nd\n' | bb comm - -
## comm unsorted input
printf 'c\na\nb\n' > a; printf 'a\nb\nc\n' > b; bb comm a b
## comm duplicate lines
printf 'a\na\nb\n' > a; printf 'a\nb\nb\n' > b; bb comm a b
## comm no final newline
printf 'a\nb' > a; printf 'b\nc' > b; bb comm a b | od -c
## comm empty lines
printf '\na\n' > a; printf '\nb\n' > b; bb comm a b | od -c
## comm missing operand
printf 'a\n' > a; bb comm a; echo "rc=$?"; bb comm; echo "rc=$?"
## comm too many operands
printf 'a\n' > a; bb comm a a a; echo "rc=$?"
## comm missing file
printf 'a\n' > a; bb comm a nofile; echo "rc=$?"; bb comm nofile a; echo "rc=$?"
## comm directory operand
mkdir d; printf 'a\n' > a; bb comm a d; echo "rc=$?"
## comm bad option
bb comm -x a b; echo "rc=$?"
## comm --help
bb comm --help; echo "rc=$?"
## comm -- operands
printf 'a\n' > ./-1; printf 'a\n' > b; bb comm -- -1 b
## comm case sensitive and byte order
printf 'B\na\n' > a; printf 'B\nb\n' > b; bb comm a b; printf '\377\n' > a; printf '\001\n' > b; bb comm a b | od -c
## comm long lines
printf '%0100000d\n' 1 > a; printf '%0100000d\n' 1 > b; bb comm a b | wc -c
## comm large
seq 1 50000 | sort > a; seq 25000 75000 | sort > b; bb comm a b | md5sum; bb comm -12 a b | md5sum
## comm tail of first file after second ends
printf 'a\nb\nc\n' > a; printf 'a\n' > b; bb comm a b; bb comm -1 a b; bb comm -2 a b
## comm tail of second file after first ends
printf 'a\n' > a; printf 'a\nb\nc\n' > b; bb comm a b; bb comm -2 a b; bb comm -1 a b
## comm to /dev/full
printf 'a\n' > a; bb comm a a > /dev/full; echo "rc=$?"
## comm NUL bytes split lines
printf 'a\000b\n' > a; printf 'a\000c\n' > b; bb comm a b | od -c
