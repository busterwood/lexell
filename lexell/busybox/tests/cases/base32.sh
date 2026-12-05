## base32 encode stdin
printf 'hello world\n' | bb base32; printf 'hello world\n' | bb base32 -
## base32 encode file
printf 'hello world\n' > f; bb base32 f
## base32 encode lengths 0..40
for n in $(seq 0 40); do head -c $n /dev/zero | tr '\0' 'a' | bb base32; echo "|"; done
## base32 encode binary all bytes
for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb base32 f
## base32 encode long wraps at 76
head -c 1000 /dev/zero | tr '\0' 'x' | bb base32; head -c 57 /dev/zero | bb base32; head -c 58 /dev/zero | bb base32
## base32 encode -w
head -c 100 /dev/zero | tr '\0' 'y' > f; bb base32 -w 10 f; bb base32 -w 1 f; bb base32 -w 7 f; bb base32 -w5 f; bb base32 -w 1000 f
## base32 encode -w 0 no wrapping
head -c 100 /dev/zero | tr '\0' 'y' > f; bb base32 -w 0 f | od -c | tail -3
## base32 encode -w bad
printf 'a' > f; bb base32 -w x f; echo "rc=$?"; bb base32 -w -1 f; echo "rc=$?"; bb base32 -w 99999999999 f; echo "rc=$?"
## base32 encode wrap crossing read chunks
head -c 5000 /dev/zero | tr '\0' 'z' > f; bb base32 -w 33 f | md5sum; bb base32 -w 100 f | md5sum; bb base32 -w 480 f | md5sum; bb base32 -w 641 f | md5sum
## base32 encode empty
: > f; bb base32 f | od -c; bb base32 -w 0 f | od -c
## base32 decode roundtrip
seq 1 2000 | tr '0-9' '\200-\311' | head -c 3000 > f; bb base32 f | bb base32 -d | cmp - f && echo same; bb base32 -w 0 f | bb base32 -d | cmp - f && echo same; bb base32 -w 7 f | bb base32 -d | cmp - f && echo same
## base32 decode known
bb base32 -d; echo "rc=$?"
## base32 decode with garbage characters skipped
printf 'aGVs\nbG8g\td29y bGQ=\n' | bb base32 -d; echo; printf '!!aGVsbG8=!!\n' | bb base32 -d; echo
## base32 decode no padding
printf 'aGVsbG8' | bb base32 -d; echo "rc=$?"; printf 'aGVsbA' | bb base32 -d; echo "rc=$?"; printf 'YQ' | bb base32 -d; echo "rc=$?"; printf 'YQ=' | bb base32 -d; echo "rc=$?"; printf 'YQ==' | bb base32 -d; echo "rc=$?"
## base32 decode truncated
printf 'Y' | bb base32 -d; echo "rc=$?"; printf 'aGVsbG8gd29ybGQ' | bb base32 -d; echo "rc=$?"
## base32 decode padding oddities
printf 'YQ===' | bb base32 -d | od -c; printf '==YQ' | bb base32 -d | od -c; printf 'Y=Q=' | bb base32 -d | od -c; printf 'YWI=' | bb base32 -d | od -c
## base32 decode stops at padding
printf 'YQ==YQ==' | bb base32 -d | od -c; printf 'YWJj\nYQ==\nYWJj' | bb base32 -d | od -c
## base32 decode empty
: > f; bb base32 -d f; echo "rc=$?"; printf '\n\n' | bb base32 -d; echo "rc=$?"
## base32 decode lines longer than the buffer
head -c 2000 /dev/zero | tr '\0' 'x' | bb base32 -w 0 | bb base32 -d | md5sum
## base32 decode with NUL and control bytes in input
printf 'YW\000Jj\001\nZGU=' | bb base32 -d | od -c
## base32 decode file
printf 'aGVsbG8gd29ybGQK' > f; bb base32 -d f; bb base32 -di f
## base32 -i accepted
printf 'aGVs!bG8=' | bb base32 -di | od -c
## base32 missing file
bb base32 nofile; echo "rc=$?"; bb base32 -d nofile; echo "rc=$?"
## base32 directory
mkdir d; bb base32 d; echo "rc=$?"; bb base32 -d d; echo "rc=$?"
## base32 two operands
printf 'a' > a; bb base32 a a; echo "rc=$?"
## base32 bad option
bb base32 -x; echo "rc=$?"
## base32 --help
bb base32 --help; echo "rc=$?"
## base32 -- operand
printf 'a' > ./-d; bb base32 -- -d
## base32 to /dev/full
printf 'a' > a; bb base32 a > /dev/full; echo "rc=$?"; bb base32 a | bb base32 -d > /dev/full; echo "rc=$?"
## base32 decode wrong alphabet
printf 'ABCDEFGH' | bb base32 -d | od -c
## base32 known vectors
for s in "" f fo foo foob fooba foobar; do printf '%s' "$s" | bb base32; echo "|"; done
## base32 decode known vectors
for s in "" MY====== MZXQ==== MZXW6=== MZXW6YQ= MZXW6YTB MZXW6YTBOI======; do printf '%s' "$s" | bb base32 -d; echo "|"; done
## base32 decode lowercase and digits
printf 'mzxw6ytb' | bb base32 -d; echo; printf 'MZXW6YTB01' | bb base32 -d | od -c
## base32 decode concatenated padded blocks
printf 'MY======MY======' | bb base32 -d | od -c; printf 'MZXW6===\nMZXW6===\n' | bb base32 -d | od -c
## base32 decode stitching tail across lines
echo ' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18' | bb base32 | bb base32 -d | od -c
