## join basic
printf '1 a\n2 b\n3 c\n' > a; printf '1 x\n3 y\n4 z\n' > b; bb join a b
## join stdin as first
printf '1 a\n2 b\n' > a; printf '1 x\n2 y\n' | bb join - a
## join stdin as second
printf '1 a\n2 b\n' > a; printf '1 x\n2 y\n' | bb join a -
## join both stdin is an error
printf '1 a\n' | bb join - -; echo "rc=$?"
## join -a 1
printf '1 a\n2 b\n3 c\n' > a; printf '1 x\n3 y\n4 z\n' > b; bb join -a 1 a b; bb join -a1 a b
## join -a 2
printf '1 a\n2 b\n3 c\n' > a; printf '1 x\n3 y\n4 z\n' > b; bb join -a 2 a b
## join -a 1 -a 2
printf '1 a\n2 b\n3 c\n' > a; printf '1 x\n3 y\n4 z\n' > b; bb join -a 1 -a 2 a b
## join -v 1 -v 2 unpaired only
printf '1 a\n2 b\n3 c\n' > a; printf '1 x\n3 y\n4 z\n' > b; bb join -v 1 a b; bb join -v 2 a b; bb join -v 1 -v 2 a b
## join -a and -v together is an error
printf '1 a\n' > a; bb join -a 1 -v 2 a a; echo "rc=$?"
## join bad -a value
printf '1 a\n' > a; bb join -a 3 a a; echo "rc=$?"; bb join -a 12 a a; echo "rc=$?"; bb join -v x a a; echo "rc=$?"
## join -e empty replacement
printf '1 a b\n2 c\n' > a; printf '1 x\n2 y z\n' > b; bb join -e EMPTY a b; bb join -e EMPTY -o 1.1,1.2,1.3,2.2 a b
## join -o format
printf '1 a b\n2 c d\n' > a; printf '1 x y\n2 z w\n' > b; bb join -o 1.2,2.2 a b; bb join -o 0,1.3,2.3 a b; bb join -o '2.3 1.3 0' a b; bb join -o 1.1,1.1,2.1 a b
## join -o with unpaired
printf '1 a\n2 b\n' > a; printf '1 x\n3 y\n' > b; bb join -a 1 -a 2 -o 0,1.2,2.2 a b; bb join -a 1 -a 2 -e - -o 0,1.2,2.2 a b
## join -o missing fields
printf '1 a\n' > a; printf '1 x\n' > b; bb join -o 1.5,2.5,0 a b; bb join -e NA -o 1.5,2.5,0 a b
## join -o bad formats
printf '1 a\n' > a; bb join -o 1 a a; echo "rc=$?"; bb join -o x a a; echo "rc=$?"; bb join -o 1.0 a a; echo "rc=$?"; bb join -o 3.1 a a; echo "rc=$?"; bb join -o 1.x a a; echo "rc=$?"; bb join -o 1.123456789012345678901 a a; echo "rc=$?"
## join -o empty list
printf '1 a\n' > a; bb join -o '' a a | od -c
## join -o separators
printf '1 a\n' > a; bb join -o '1.1 , 1.2,,  0' a a
## join -t separator
printf '1:a:b\n2:c:d\n' > a; printf '1:x\n2:y\n' > b; bb join -t: a b; bb join -t : a b
## join -t with empty fields
printf '1::b\n2:c:\n' > a; printf '1:x\n2:\n' > b; bb join -t: a b; bb join -t: -e E a b
## join -t with spaces in data
printf '1,a b\n2,c d\n' > a; printf '1,x y\n' > b; bb join -t, a b
## join -t bad
printf '1\n' > a; bb join -t ab a a; echo "rc=$?"; bb join -t '' a a; echo "rc=$?"
## join -1 -2 join fields
printf 'a 1\nb 2\nc 3\n' > a; printf '1 x\n2 y\n4 z\n' > b; bb join -1 2 -2 1 a b; bb join -1 2 a b | od -c
## join -1 -2 only
printf 'a 1\nb 2\n' > a; printf '1 x\n2 y\n' > b; bb join -2 1 -1 2 a b
## join field 0 error
printf 'a\n' > a; bb join -1 0 a a; echo "rc=$?"; bb join -2 0 a a; echo "rc=$?"; bb join -1 x a a; echo "rc=$?"; bb join -1 -1 a a; echo "rc=$?"
## join field beyond line
printf '1 a\n2\n' > a; printf '1 x\n' > b; bb join -1 3 -2 3 a b | od -c; bb join -1 2 -2 2 a b
## join many to many
printf 'a 1\na 2\nb 3\n' > a; printf 'a A\na B\na C\nb D\n' > b; bb join a b
## join many to many with unpaired
printf 'a 1\na 2\nc 3\n' > a; printf 'a A\nb B\n' > b; bb join -a1 -a2 a b
## join multiple blanks
printf '1   a    b\n2\t\tc\n' > a; printf '1 x\n2    y\n' > b; bb join a b
## join leading blanks
printf '  1 a\n 2 b\n' > a; printf '1 x\n2 y\n' > b; bb join a b | od -c
## join empty lines
printf '\n1 a\n' > a; printf '\n1 x\n' > b; bb join a b | od -c; bb join -a1 -a2 a b | od -c
## join empty files
: > a; printf '1 x\n' > b; bb join a b; echo "rc=$?"; bb join -a 2 a b; bb join -a 1 b a; bb join a a
## join no final newline
printf '1 a' > a; printf '1 x' > b; bb join a b | od -c
## join unsorted input is not reordered
printf '2 a\n1 b\n' > a; printf '1 x\n2 y\n' > b; bb join a b; bb join -a1 -a2 a b
## join string comparison by bytes
printf 'B 1\na 2\n' > a; printf 'B x\na y\n' > b; bb join a b
## join missing operand
printf '1 a\n' > a; bb join a; echo "rc=$?"; bb join; echo "rc=$?"; bb join a a a; echo "rc=$?"
## join missing file
printf '1 a\n' > a; bb join a nofile; echo "rc=$?"; bb join nofile a; echo "rc=$?"
## join directory
mkdir d; printf '1 a\n' > a; bb join a d; echo "rc=$?"
## join bad option
bb join -x a b; echo "rc=$?"
## join --help
bb join --help; echo "rc=$?"
## join -- operands
printf '1 a\n' > ./-a; bb join -- -a -a
## join long fields
printf '%0100000d x\n' 1 > a; printf '%0100000d y\n' 1 > b; bb join a b | wc -c
## join same file twice
printf '1 a\n2 b\n' > a; bb join a a
## join with -e empty field values
printf '1  \n' > a; printf '1 x\n' > b; bb join -t' ' -e E a b
## join NUL bytes split
printf '1 a\0002 b\n' > a; printf '1 x\n2 y\n' > b; bb join a b
## join large
seq 1 20000 | sed 's/$/ a/' > a; seq 1 2 20000 | sed 's/$/ b/' > b; bb join a b | md5sum; bb join -a1 a b | md5sum; bb join -v1 a b | md5sum
## join to /dev/full
printf '1 a\n' > a; bb join a a > /dev/full; echo "rc=$?"
## join -v with -o
printf '1 a\n2 b\n' > a; printf '1 x\n' > b; bb join -v 1 -o 1.2,0 a b
## join -t with join field and format 0
printf 'k;1;2\n' > a; printf 'k;3\n' > b; bb join -t';' -o 0,1.3,2.2 a b
