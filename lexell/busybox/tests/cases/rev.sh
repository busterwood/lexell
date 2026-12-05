## rev a file
printf 'abc\nhello world\n' > f; bb rev f
## rev stdin
printf 'abc\n123\n' | bb rev
## rev with dash
printf 'abc\n' | bb rev -
## rev several files
printf 'abc\n' > a; printf 'xyz\n' > b; bb rev a b
## rev empty file
: > f; bb rev f; echo "rc=$?"
## rev blank lines
printf '\n\n\n' > f; bb rev f | od -c
## rev no final newline
printf 'abc\ndef' > f; bb rev f | od -c
## rev single char lines
printf 'a\nb\n' > f; bb rev f
## rev a lone newline and a lone char
printf '\na' > f; bb rev f | od -c
## rev UTF-8
printf 'h\xc3\xa9llo w\xc3\xb6rld \xe2\x82\xac\xf0\x9f\x98\x80x\n' > f; bb rev f | od -c
## rev invalid UTF-8 is left alone
printf 'ab\xffcd\n\xc3\nxy\xc3(\n' > f; bb rev f | od -c
## rev NUL in the line truncates it
printf 'ab\0cd\nef\n' > f; bb rev f | od -c
## rev NUL then no newline
printf 'ab\0cd' > f; bb rev f | od -c
## rev CR LF
printf 'abc\r\n' > f; bb rev f | od -c
## rev long line
head -c 100000 /dev/zero | tr '\0' 'a' > f; printf 'XYZ\n' >> f; bb rev f | head -c 20 | od -c; bb rev f | wc -c
## rev many lines
seq 1 50000 > f; bb rev f | md5sum
## rev missing file continues
printf 'abc\n' > a; bb rev nofile a; echo "rc=$?"
## rev directory
mkdir d; bb rev d; echo "rc=$?"
## rev unknown option
bb rev -x; echo "rc=$?"
## rev --help
bb rev --help; echo "rc=$?"
## rev overlong UTF-8
printf '\xc1\xbfab\n' > f; bb rev f | od -c
## rev six byte sequence
printf 'a\xfc\x84\x80\x80\x80\x80b\n' > f; bb rev f | od -c
## rev tabs and spaces
printf '  a\tb  \n' > f; bb rev f | od -c
