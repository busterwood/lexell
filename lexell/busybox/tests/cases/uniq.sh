## uniq collapses adjacent duplicates
printf 'a\na\nb\nb\nb\na\n' > f; bb uniq f
## uniq stdin
printf 'a\na\nb\n' | bb uniq; printf 'a\na\nb\n' | bb uniq -
## uniq -c counts
printf 'a\na\nb\nc\nc\nc\n' > f; bb uniq -c f
## uniq -c large counts width
seq 1 3 | bb uniq -c; (for i in $(seq 1 12345); do echo x; done) | bb uniq -c
## uniq -d only duplicates
printf 'a\na\nb\nc\nc\nc\nd\n' > f; bb uniq -d f; bb uniq -dc f
## uniq -u only unique
printf 'a\na\nb\nc\nc\nc\nd\n' > f; bb uniq -u f; bb uniq -uc f
## uniq -d -u together
printf 'a\na\nb\n' > f; bb uniq -du f; echo "rc=$?"
## uniq -i ignores case
printf 'a\nA\nb\nB\nb\n' > f; bb uniq -i f; bb uniq -ic f
## uniq -f skips fields
printf 'x a\ny a\nz b\n  w   b\n' > f; bb uniq -f 1 f; bb uniq -f1 -c f
## uniq -s skips chars
printf 'xa1\nya1\nza2\n' > f; bb uniq -s 1 f; bb uniq -s 2 f; bb uniq -s 99 f
## uniq -w compares first N chars
printf 'abc1\nabc2\nabd3\nab\n' > f; bb uniq -w 3 f; bb uniq -w 2 f; bb uniq -w 0 f
## uniq -f -s -w together
printf 'f1 xabc1\nf2 yabc2\nf3 zzzzz\n' > f; bb uniq -f 1 -s 1 -w 3 f
## uniq -f beyond fields
printf 'a b\nc d\n\n\n' > f; bb uniq -f 5 f | od -c
## uniq -z NUL-terminated
printf 'a\000a\000b\000' | bb uniq -z | od -c; printf 'a\na\000a\na\000' | bb uniq -z | od -c
## uniq empty lines
printf '\n\n\na\n\n' > f; bb uniq f | od -c; bb uniq -c f
## uniq no final newline
printf 'a\na\nb' > f; bb uniq f | od -c; printf 'a\na' | bb uniq -c | od -c
## uniq empty file
: > f; bb uniq f; echo "rc=$?"; bb uniq -c f
## uniq input and output files
printf 'a\na\nb\n' > f; bb uniq f out; cat out; bb uniq - out2 < f; cat out2
## uniq output dash is stdout
printf 'a\na\nb\n' > f; bb uniq f -; bb uniq - - < f
## uniq too many operands
printf 'a\n' > f; bb uniq f g h; echo "rc=$?"
## uniq missing input
bb uniq nofile; echo "rc=$?"
## uniq unwritable output
printf 'a\n' > f; bb uniq f /nonexistent/x; echo "rc=$?"
## uniq directory input
mkdir d; bb uniq d; echo "rc=$?"
## uniq bad numbers
printf 'a\n' > f; bb uniq -f x f; echo "rc=$?"; bb uniq -s -1 f; echo "rc=$?"; bb uniq -w x f; echo "rc=$?"
## uniq bad option
bb uniq -x; echo "rc=$?"
## uniq --help
bb uniq --help; echo "rc=$?"
## uniq options after operand
printf 'a\na\n' > f; bb uniq f -c; echo "rc=$?"
## uniq -- operand
printf 'a\na\n' > ./-c; bb uniq -- -c
## uniq NUL bytes split lines
printf 'a\000b\000b\n' | bb uniq | od -c
## uniq CRLF is different
printf 'a\r\na\nb\r\n' | bb uniq | od -c
## uniq long lines
printf '%0100000d\n%0100000d\n%0100001d\n' 1 1 1 | bb uniq -c | cut -c 1-12
## uniq many lines
seq 1 100000 | sed 's/.$//' | bb uniq -c | md5sum
## uniq -c -d with count
printf 'a\nb\nb\n' | bb uniq -cd; printf 'a\nb\nb\n' | bb uniq -cu
## uniq compare high bytes case
printf '\300\n\340\n' | bb uniq -i | od -c
## uniq to /dev/full
printf 'a\n' > f; bb uniq f > /dev/full; echo "rc=$?"
## uniq -f whitespace kinds
printf 'a\tx\nb\t x\nc x\n' > f; bb uniq -f 1 f
## uniq -w with -i
printf 'ABCd\nabce\nabx\n' > f; bb uniq -i -w 3 f
## uniq stdin position
printf 'a\na\nb\n' > f; (bb uniq; echo end) < f
