## strings default
printf 'abc\0hello world\0\x01xy\0test1\n' > f; bb strings f
## strings from stdin
printf 'abc\0hello world\0' | bb strings
## strings dash
printf 'abcdef\0' | bb strings -
## strings -f names the file
printf 'abcdef\0' > f; bb strings -f f
## strings -f with stdin
printf 'abcdef\0' | bb strings -f
## strings -f with dash
printf 'abcdef\0' | bb strings -f -
## strings -o offsets
printf '\0\0abcdef\0\0\0ghijk\0' > f; bb strings -o f
## strings -t d
printf '\0\0abcdef\0\0\0ghijk\0' > f; bb strings -t d f
## strings -t o
printf '\0\0abcdef\0\0\0ghijk\0' > f; bb strings -t o f
## strings -t x
printf '%0300d' 0 | tr 0 '\0' > f; printf 'abcdef\0' >> f; bb strings -t x f
## strings -t bad radix
printf 'abcdef' > f; bb strings -t z f; echo "rc=$?"
## strings -t long radix
printf 'abcdef' > f; bb strings -t dd f; echo "rc=$?"
## strings -t empty radix
printf 'abcdef' > f; bb strings -t '' f; echo "rc=$?"
## strings -n 2
printf 'a\0ab\0abc\0abcd\0' > f; bb strings -n 2 f
## strings -n 1
printf 'a\0ab\0' > f; bb strings -n 1 f
## strings -n 10
printf 'abcdefghi\0abcdefghij\0' > f; bb strings -n 10 f
## strings -n 0 is an error
printf 'abcd' > f; bb strings -n 0 f; echo "rc=$?"
## strings -n x is an error
printf 'abcd' > f; bb strings -n x f; echo "rc=$?"
## strings -n negative
printf 'abcd' > f; bb strings -n -3 f; echo "rc=$?"
## strings -a is accepted
printf 'abcdef\0' > f; bb strings -a f
## strings tabs are printable
printf 'ab\tcd\0x\ty\0' > f; bb strings f | od -c
## strings high bytes break strings
printf 'abc\xffdef\xc3\xa9ghij\0' > f; bb strings f
## strings DEL and newline break strings
printf 'abcd\x7fefgh\nijkl\0' > f; bb strings f
## strings string at end of file without terminator
printf '\0\0abcdef' > f; bb strings f; bb strings -o f
## strings several files with -f
printf 'abcd\0' > a; printf 'efgh\0' > b; bb strings -f a b
## strings several files with offsets
printf 'abcd\0' > a; printf '\0\0efgh\0' > b; bb strings -fo a b
## strings missing file continues
printf 'abcd\0' > a; bb strings nofile a; echo "rc=$?"
## strings directory
mkdir d; bb strings d; echo "rc=$?"
## strings empty file
: > f; bb strings f; echo "rc=$?"
## strings unknown option
bb strings -x; echo "rc=$?"
## strings --help
bb strings --help; echo "rc=$?"
## strings long printable run
head -c 200000 /dev/zero | tr '\0' 'q' > f; bb strings f | wc -c
## strings binary data md5
seq 1 100000 | gzip -n > f; cp f g; bb strings -fo f | sed 's/^f/g/' | md5sum; bb strings -fo g | md5sum
## strings file named like standard input is a file
printf 'abcdef\0' > 'standard input'; bb strings 'standard input'; echo "rc=$?"
## strings -fn combined
printf 'abc\0abcd\0' > f; bb strings -fn3 f
## strings -ot
printf 'abcd\0' > f; bb strings -o -t x f; bb strings -t x -o f
