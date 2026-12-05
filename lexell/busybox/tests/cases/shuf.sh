## shuf stdin keeps all lines
seq 1 50 > f; bb shuf < f | sort -n | md5sum; bb shuf f | sort -n | md5sum; bb shuf - < f | sort -n | md5sum
## shuf line count
seq 1 1000 | bb shuf | wc -l
## shuf is a permutation with duplicates
printf 'a\na\nb\nc\nc\n' | bb shuf | sort
## shuf empty input
: > f; bb shuf f | od -c; echo "rc=$?"
## shuf single line
printf 'only\n' | bb shuf
## shuf no final newline
printf 'a\nb' | bb shuf | sort
## shuf -n count
seq 1 100 > f; bb shuf -n 5 f | wc -l; bb shuf -n 0 f | wc -c; bb shuf -n 1000 f | wc -l; bb shuf -n5 f | sort -u | wc -l
## shuf -n bad
seq 1 3 > f; bb shuf -n x f; echo "rc=$?"; bb shuf -n -1 f; echo "rc=$?"; bb shuf -n 99999999999 f; echo "rc=$?"
## shuf -e arguments
bb shuf -e a b c d | sort; bb shuf -e | od -c; bb shuf -e -n 2 a b c d e | wc -l; bb shuf -e 'x y' 'z' | sort
## shuf -i range
bb shuf -i 1-10 | sort -n | tr '\n' ' '; echo; bb shuf -i 5-5; bb shuf -i 0-0; bb shuf -i 7-9 -n 2 | wc -l
## shuf -i bad
bb shuf -i 5-1; echo "rc=$?"; bb shuf -i 5; echo "rc=$?"; bb shuf -i a-b; echo "rc=$?"; bb shuf -i 1-; echo "rc=$?"; bb shuf -i -5; echo "rc=$?"
## shuf -i big values
bb shuf -i 18446744073709551600-18446744073709551615 | sort | head -3; bb shuf -i 0-4294967295; echo "rc=$?"; bb shuf -i 18446744073709551616-18446744073709551617; echo "rc=$?"
## shuf -i with operand is usage error
bb shuf -i 1-3 x; echo "rc=$?"
## shuf -e and -i are exclusive
bb shuf -e -i 1-3 a; echo "rc=$?"
## shuf -z
printf 'a\000b\000c\000' | bb shuf -z | sort -z | od -c; bb shuf -z -e x y | sort -z | od -c
## shuf -z -i
bb shuf -z -i 1-3 | tr '\0' ' ' | wc -w
## shuf -o output file
seq 1 20 > f; bb shuf -o out f; sort -n out | md5sum; bb shuf f -o f; sort -n f | md5sum; rm f out
## shuf -o unwritable
seq 1 3 > f; bb shuf -o /nonexistent/x f; echo "rc=$?"
## shuf two operands usage
seq 1 3 > f; bb shuf f f; echo "rc=$?"
## shuf missing file
bb shuf nofile; echo "rc=$?"
## shuf directory
mkdir d; bb shuf d; echo "rc=$?"
## shuf bad option
bb shuf -x; echo "rc=$?"
## shuf --help
bb shuf --help; echo "rc=$?"
## shuf randomness differs between runs
seq 1 100 > f; a=$(bb shuf f | md5sum); b=$(bb shuf f | md5sum); [ "$a" != "$b" ] && echo different
## shuf -n early stop permutation
seq 1 100 > f; bb shuf -n 10 f | sort -u | wc -l; bb shuf -n 10 f | sort -n | awk '$1<1||$1>100' | wc -l
## shuf long lines
printf '%0100000d\n%0100000d\n' 1 2 | bb shuf | wc -c
## shuf to /dev/full
seq 1 3 > f; bb shuf f > /dev/full; echo "rc=$?"
## shuf large input
seq 1 100000 | bb shuf | sort -n | md5sum
## shuf CRLF and blank lines
printf 'a\r\n\n\nb\r\n' | bb shuf | sort | od -c
