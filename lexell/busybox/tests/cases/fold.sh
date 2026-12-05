## fold default width 80
printf '%0200d\n' 7 > f; bb fold f
## fold -w
printf 'abcdefghijklmnopqrstuvwxyz\n' > f; bb fold -w 10 f; bb fold -w10 f; bb fold -w 1 f; bb fold -w 26 f; bb fold -w 25 f
## fold legacy -N
printf 'abcdefghijklmnopqrstuvwxyz\n' > f; bb fold -5 f; bb fold -12 f
## fold -s breaks at spaces
printf 'the quick brown fox jumps over the lazy dog\n' > f; bb fold -s -w 10 f; bb fold -sw 15 f; bb fold -s -w 5 f
## fold -s with long word
printf 'a verylongwordthatexceeds width\n' > f; bb fold -s -w 8 f
## fold -s with tabs
printf 'a\tb c\td e f g\n' > f; bb fold -s -w 10 f | od -c
## fold -b counts bytes
printf 'a\tb\tc\n' > f; bb fold -b -w 3 f | od -c; bb fold -w 9 f | od -c
## fold tabs count to next stop
printf 'a\tb\tc\td\n' > f; bb fold -w 10 f | od -c; bb fold -w 8 f | od -c; bb fold -w 3 f | od -c
## fold backspace and CR
printf 'abc\bde\n12345\r6789\n' > f; bb fold -w 4 f | od -c
## fold utf-8 counts characters
printf '\303\251\303\251\303\251\303\251\303\251\303\251\n' > f; bb fold -w 4 f | od -c; bb fold -b -w 4 f | od -c
## fold exact width lines
printf '12345\n1234567890\n' > f; bb fold -w 5 f | od -c
## fold short lines unchanged
printf 'ab\ncd\n\n\nef\n' > f; bb fold -w 10 f | od -c
## fold no final newline
printf 'abcdefghij' > f; bb fold -w 4 f | od -c; printf 'abcd' | bb fold -w 4 | od -c
## fold empty file
: > f; bb fold f; echo "rc=$?"
## fold stdin
printf 'abcdefghij\n' | bb fold -w 4; printf 'abcdefghij\n' | bb fold -w 4 -
## fold several files
printf 'abcdef\n' > a; printf 'ghijkl\n' > b; bb fold -w 4 a b
## fold missing file
printf 'abcdef\n' > a; bb fold nofile a; echo "rc=$?"
## fold directory
mkdir d; bb fold d; echo "rc=$?"
## fold bad width
bb fold -w 0 f; echo "rc=$?"; bb fold -w 10001 f; echo "rc=$?"; bb fold -w x f; echo "rc=$?"; bb fold -w -5 f; echo "rc=$?"
## fold max width
printf '%02000d\n' 1 | bb fold -w 10000 | wc -c; printf 'x\n' | bb fold -w 10000
## fold bad option
bb fold -x; echo "rc=$?"
## fold --help
bb fold --help; echo "rc=$?"
## fold -w without argument
bb fold -w; echo "rc=$?"
## fold -- then dash file
printf 'abcdef\n' > ./-5; bb fold -w 3 -- -5
## fold NUL bytes
printf 'ab\000cd\000ef\n' | bb fold -w 3 | od -c
## fold long input
seq 1 100000 | tr '\n' ' ' | bb fold -s -w 60 | md5sum; seq 1 100000 | tr '\n' ' ' | bb fold -w 77 | md5sum
## fold w 1 with tabs
printf 'a\tb\n' | bb fold -w 1 | od -c
## fold -s leading spaces
printf '   abc def ghi jkl\n' | bb fold -s -w 6 | od -c
## fold -s spaces at break
printf 'aaaa bbbb cccc\n' | bb fold -s -w 4 | od -c; printf 'aaaa  bbbb\n' | bb fold -s -w 5 | od -c
## fold to /dev/full
printf 'abc\n' > f; bb fold f > /dev/full; echo "rc=$?"
## fold options -b -s -w clustered
printf 'a bcdefg hijk\n' > f; bb fold -bsw 5 f; bb fold -sbw5 f
## fold legacy digits in operands
printf 'abcdefgh\n' > ./-3; bb fold -- -3; echo "rc=$?"
