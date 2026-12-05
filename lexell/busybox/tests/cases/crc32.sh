## crc32 file
printf 'hello world\n' > f; bb crc32 f
## crc32 stdin
printf 'hello world\n' | bb crc32; printf 'hello world\n' | bb crc32 -
## crc32 multiple
printf 'abc' > a; printf 'defg' > b; bb crc32 a b; bb crc32 a - b < a
## crc32 empty
: > f; bb crc32 f; bb crc32 < f
## crc32 known value
printf '123456789' | bb crc32; printf '123456789' > f; bb crc32 f
## crc32 all bytes
for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb crc32 f
## crc32 large
seq 1 300000 > f; bb crc32 f; head -c 5000000 /dev/zero > f; bb crc32 f
## crc32 length wider than one byte
head -c 70000 /dev/zero > f; bb crc32 f; head -c 16777216 /dev/zero > f; bb crc32 f
## crc32 missing file continues
printf 'abc' > f; bb crc32 nofile f; echo "rc=$?"; bb crc32 nofile; echo "rc=$?"
## crc32 directory dies
mkdir d; printf 'abc' > f; bb crc32 f d f; echo "rc=$?"
## crc32 bad option
bb crc32 -x; echo "rc=$?"
## crc32 --help
bb crc32 --help; echo "rc=$?"
## crc32 -- operand
printf 'abc' > ./-x; bb crc32 -- -x
## crc32 to /dev/full
printf 'abc' > f; bb crc32 f > /dev/full; echo "rc=$?"
## crc32 file named like a number
printf 'abc' > 5; bb crc32 5
## crc32 -n is not an option
printf 'abc' > f; bb crc32 -n f; echo "rc=$?"
