## base64 encode stdin
printf 'hello world\n' | bb base64; printf 'hello world\n' | bb base64 -
## base64 encode file
printf 'hello world\n' > f; bb base64 f
## base64 encode lengths 0..40
for n in $(seq 0 40); do head -c $n /dev/zero | tr '\0' 'a' | bb base64; echo "|"; done
## base64 encode binary all bytes
for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb base64 f
## base64 encode long wraps at 76
head -c 1000 /dev/zero | tr '\0' 'x' | bb base64; head -c 57 /dev/zero | bb base64; head -c 58 /dev/zero | bb base64
## base64 encode -w
head -c 100 /dev/zero | tr '\0' 'y' > f; bb base64 -w 10 f; bb base64 -w 1 f; bb base64 -w 7 f; bb base64 -w5 f; bb base64 -w 1000 f
## base64 encode -w 0 no wrapping
head -c 100 /dev/zero | tr '\0' 'y' > f; bb base64 -w 0 f | od -c | tail -3
## base64 encode -w bad
printf 'a' > f; bb base64 -w x f; echo "rc=$?"; bb base64 -w -1 f; echo "rc=$?"; bb base64 -w 99999999999 f; echo "rc=$?"
## base64 encode wrap crossing read chunks
head -c 5000 /dev/zero | tr '\0' 'z' > f; bb base64 -w 33 f | md5sum; bb base64 -w 100 f | md5sum; bb base64 -w 480 f | md5sum; bb base64 -w 641 f | md5sum
## base64 encode empty
: > f; bb base64 f | od -c; bb base64 -w 0 f | od -c
## base64 decode roundtrip
seq 1 2000 | tr '0-9' '\200-\311' | head -c 3000 > f; bb base64 f | bb base64 -d | cmp - f && echo same; bb base64 -w 0 f | bb base64 -d | cmp - f && echo same; bb base64 -w 7 f | bb base64 -d | cmp - f && echo same
## base64 decode known
bb base64 -d; echo "rc=$?"
## base64 decode with garbage characters skipped
printf 'aGVs\nbG8g\td29y bGQ=\n' | bb base64 -d; echo; printf '!!aGVsbG8=!!\n' | bb base64 -d; echo
## base64 decode no padding
printf 'aGVsbG8' | bb base64 -d; echo "rc=$?"; printf 'aGVsbA' | bb base64 -d; echo "rc=$?"; printf 'YQ' | bb base64 -d; echo "rc=$?"; printf 'YQ=' | bb base64 -d; echo "rc=$?"; printf 'YQ==' | bb base64 -d; echo "rc=$?"
## base64 decode truncated
printf 'Y' | bb base64 -d; echo "rc=$?"; printf 'aGVsbG8gd29ybGQ' | bb base64 -d; echo "rc=$?"
## base64 decode padding oddities
printf 'YQ===' | bb base64 -d | od -c; printf '==YQ' | bb base64 -d | od -c; printf 'Y=Q=' | bb base64 -d | od -c; printf 'YWI=' | bb base64 -d | od -c
## base64 decode stops at padding
printf 'YQ==YQ==' | bb base64 -d | od -c; printf 'YWJj\nYQ==\nYWJj' | bb base64 -d | od -c
## base64 decode empty
: > f; bb base64 -d f; echo "rc=$?"; printf '\n\n' | bb base64 -d; echo "rc=$?"
## base64 decode lines longer than the buffer
head -c 2000 /dev/zero | tr '\0' 'x' | bb base64 -w 0 | bb base64 -d | md5sum
## base64 decode with NUL and control bytes in input
printf 'YW\000Jj\001\nZGU=' | bb base64 -d | od -c
## base64 decode file
printf 'aGVsbG8gd29ybGQK' > f; bb base64 -d f; bb base64 -di f
## base64 -i accepted
printf 'aGVs!bG8=' | bb base64 -di | od -c
## base64 missing file
bb base64 nofile; echo "rc=$?"; bb base64 -d nofile; echo "rc=$?"
## base64 directory
mkdir d; bb base64 d; echo "rc=$?"; bb base64 -d d; echo "rc=$?"
## base64 two operands
printf 'a' > a; bb base64 a a; echo "rc=$?"
## base64 bad option
bb base64 -x; echo "rc=$?"
## base64 --help
bb base64 --help; echo "rc=$?"
## base64 -- operand
printf 'a' > ./-d; bb base64 -- -d
## base64 to /dev/full
printf 'a' > a; bb base64 a > /dev/full; echo "rc=$?"; bb base64 a | bb base64 -d > /dev/full; echo "rc=$?"
## base64 decode wrong alphabet
printf 'ABCDEFGH' | bb base64 -d | od -c
## base64 known vectors
for s in "" f fo foo foob fooba foobar; do printf '%s' "$s" | bb base64; echo "|"; done
## base64 decode known vectors
for s in "" Zg== Zm8= Zm9v Zm9vYg== Zm9vYmE= Zm9vYmFy; do printf '%s' "$s" | bb base64 -d; echo "|"; done
## base64 plus and slash
printf '\377\376\375\374' | bb base64; printf '+/+/' | bb base64 -d | od -c
