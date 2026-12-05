## xxd default
printf 'hello world, this is a test\nsecond line\n' > f; bb xxd f
## xxd stdin
printf 'abc' | bb xxd
## xxd stdin dash
printf 'abc' | bb xxd -
## xxd binary
printf '\000\001\002\377\376\200\177\n\t' > f; bb xxd f
## xxd empty
: > f; bb xxd f; echo "rc=$?"
## xxd partial last line
printf '12345678901234567' > f; bb xxd f
## xxd exact line
printf '1234567890123456' > f; bb xxd f
## xxd no collapse of repeats
head -c 100 /dev/zero > f; bb xxd f
## xxd -g1
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -g1 f
## xxd -g4
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -g4 f
## xxd -g3
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -g 3 f
## xxd -g0
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -g0 f
## xxd -g16
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -g16 f
## xxd -g bigger than cols
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -g20 f
## xxd -c8
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -c8 f
## xxd -c 4 -g 2
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -c 4 -g 2 f
## xxd -c1
printf 'ABC' > f; bb xxd -c1 f
## xxd -c0
printf 'ABC' > f; bb xxd -c0 f; echo "rc=$?"
## xxd -l length
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -l 5 f
## xxd -l 0
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -l 0 f; echo "rc=$?"
## xxd -l hex
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -l 0x10 f
## xxd -s skip
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -s 4 f
## xxd -s and -l
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -s 4 -l 6 f
## xxd -s beyond eof
printf 'ABC' > f; bb xxd -s 10 f; echo "rc=$?"
## xxd -s stdin
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -s 4 < f
## xxd -s pipe
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' | bb xxd -s 4; echo "rc=$?"
## xxd -o display offset
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -o 0x100 f
## xxd -o negative
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -o -16 f
## xxd -o bad
printf 'ABC' > f; bb xxd -o zz f; echo "rc=$?"
## xxd -p plain
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij' > f; bb xxd -p f
## xxd -ps
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij' > f; bb xxd -ps f
## xxd -p -c 8
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -p -c 8 f
## xxd -p -c 0 single line
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn' > f; bb xxd -p -c 0 f; echo "[rc=$?]"
## xxd -p exact line
printf '123456789012345678901234567890' > f; bb xxd -p f
## xxd -p empty
: > f; bb xxd -p f; echo "rc=$?"
## xxd -i C include
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' > f; bb xxd -i f
## xxd -i stdin
printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' | bb xxd -i
## xxd -i name starting with digit
printf 'ABC' > 1file.txt; bb xxd -i 1file.txt
## xxd -i name with punctuation
printf 'ABC' > 'a-b.c d'; bb xxd -i 'a-b.c d'
## xxd -i -c 4
printf 'ABCDEFGHIJ' > f; bb xxd -i -c 4 f
## xxd -i -g ignored
printf 'ABCDEFGHIJ' > f; bb xxd -i -g 4 f
## xxd -i empty
: > f; bb xxd -i f
## xxd -i missing file
bb xxd -i /nonexistent; echo "rc=$?"
## xxd -a accepted
head -c 100 /dev/zero > f; bb xxd -a f | head -3
## xxd missing file
bb xxd /nonexistent; echo "rc=$?"
## xxd directory
mkdir d; bb xxd d; echo "rc=$?"
## xxd two files is an error
printf 'A' > a; printf 'B' > b; bb xxd a b; echo "rc=$?"
## xxd bad option
bb xxd -z; echo "rc=$?"
## xxd bad -l
bb xxd -l x; echo "rc=$?"
## xxd bad -l too big
bb xxd -l 4294967296; echo "rc=$?"
## xxd bad -s
bb xxd -s -5 f; echo "rc=$?"
## xxd bad -c
bb xxd -c x f; echo "rc=$?"
## xxd bad -g
bb xxd -g -1 f; echo "rc=$?"
## xxd --help
bb xxd --help; echo "rc=$?"
## xxd -r basic
printf '00000000: 4142 4344 450a                             ABCDE.\n' | bb xxd -r; echo "rc=$?"
## xxd -r round trip
printf 'hello world, this is a test\nsecond line\n\000\001\377' > f; bb xxd f | bb xxd -r > g; cmp f g && echo same
## xxd -r from file
printf '00000000: 4142 4344\n' > h; bb xxd -r h
## xxd -r offsets and gaps to a file
printf '00000000: 4142\n00000008: 4344\n' > h; bb xxd -r h > out; od -An -tx1 out
## xxd -r backwards offset to file
printf '00000008: 4142\n00000002: 4344\n' > h; bb xxd -r h > out; od -An -tx1 out
## xxd -r backwards offset to pipe
printf '00000008: 4142\n00000002: 4344\n' > h; bb xxd -r h | od -An -tx1; echo "rc=${PIPESTATUS[0]}"
## xxd -r gap to a pipe writes zeros
printf '00000000: 4142\n00000008: 4344\n' > h; bb xxd -r h | od -An -tx1
## xxd -r -p plain
printf '4142 4344\n4546\n' | bb xxd -r -p; echo
## xxd -r -p with spaces and newlines
printf '41 42\n43\n 44 \n' | bb xxd -r -p; echo
## xxd -r -p odd nibbles join through newline
printf '4\n1 4\n2\n' | bb xxd -r -p; echo
## xxd -r -p one bad char tolerated
printf '31 !3 0a' | bb xxd -r -p | od -An -c
## xxd -r -p two bad chars drop line
printf '31 !!343434\n30 0a' | bb xxd -r -p | od -An -c
## xxd -r -p single nibble then non-hex
printf '3z41' | bb xxd -r -p | od -An -c
## xxd -r -p uppercase
printf '4A4b4C' | bb xxd -r -p; echo
## xxd -r -s offset
printf '00000000: 4142\n' | bb xxd -r -s 4 > out; od -An -tx1 out
## xxd -r -s bad
printf '00000000: 4142\n' | bb xxd -r -s x; echo "rc=$?"
## xxd -r -s negative
printf '00000000: 4142\n' | bb xxd -r -s -4; echo "rc=$?"
## xxd -r bad address
printf 'zz: 4142\n' | bb xxd -r; echo "rc=$?"
## xxd -r address then letters
printf '0000000g: 4142\n' | bb xxd -r; echo "rc=$?"
## xxd -r empty line is an error
printf '00000000: 41\n\n' | bb xxd -r; echo "rc=$?"
## xxd -r negative address
printf -- '-10: 4142\n' | bb xxd -r; echo "rc=$?"
## xxd -r nibble across lines
printf '00000000: 4\n00000000: 1\n' | bb xxd -r; echo "rc=$?"
## xxd -r address without colon
printf '00000000 4142 4344\n' | bb xxd -r; echo
## xxd -r ascii column ignored
printf '00000000: 4142  AB..\n' | bb xxd -r; echo
## xxd -r missing file
bb xxd -r /nonexistent; echo "rc=$?"
## xxd -r empty input
: | bb xxd -r; echo "rc=$?"
## xxd -r -p empty input
: | bb xxd -r -p; echo "rc=$?"
## xxd -r from a real dump of binary
head -c 3000 /dev/zero | tr '\0' 'Q' > f; bb xxd f | bb xxd -r | cmp - f && echo same
## xxd -r -p round trip
printf 'binary \000\001\002 data' > f; bb xxd -p f | bb xxd -r -p | cmp - f && echo same
## xxd -r with -c ignored
printf '00000000: 4142 4344\n' | bb xxd -r -c 2; echo
## xxd -r seek in output file with existing data
printf 'XXXXXXXXXX' > out; printf '00000004: 4142\n' | bb xxd -r >> out 2>&1; od -An -c out
## xxd -r high offset to file
printf '00001000: 41\n' | bb xxd -r > out; stat -c %s out
## xxd option cluster
printf 'ABCDEFGH' > f; bb xxd -ps f
## xxd -c bigger than data
printf 'ABC' > f; bb xxd -c 32 f
## xxd -g 2 default explicit
printf 'ABCDEFGHIJKLMNOPQ' > f; bb xxd -g 2 f
## xxd non-printable ascii column
printf '\001\037 ~\177\200\377' > f; bb xxd f
