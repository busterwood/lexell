## cksum file
printf 'hello world\n' > f; bb cksum f
## cksum stdin
printf 'hello world\n' | bb cksum; printf 'hello world\n' | bb cksum -
## cksum multiple
printf 'abc' > a; printf 'defg' > b; bb cksum a b; bb cksum a - b < a
## cksum empty
: > f; bb cksum f; bb cksum < f
## cksum known value
printf '123456789' | bb cksum; printf '123456789' > f; bb cksum f
## cksum all bytes
for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb cksum f
## cksum large
seq 1 300000 > f; bb cksum f; head -c 5000000 /dev/zero > f; bb cksum f
## cksum length wider than one byte
head -c 70000 /dev/zero > f; bb cksum f; head -c 16777216 /dev/zero > f; bb cksum f
## cksum missing file continues
printf 'abc' > f; bb cksum nofile f; echo "rc=$?"; bb cksum nofile; echo "rc=$?"
## cksum directory dies
mkdir d; printf 'abc' > f; bb cksum f d f; echo "rc=$?"
## cksum bad option
bb cksum -x; echo "rc=$?"
## cksum --help
bb cksum --help; echo "rc=$?"
## cksum -- operand
printf 'abc' > ./-x; bb cksum -- -x
## cksum to /dev/full
printf 'abc' > f; bb cksum f > /dev/full; echo "rc=$?"
## cksum file named like a number
printf 'abc' > 5; bb cksum 5
## cksum -n is not an option
printf 'abc' > f; bb cksum -n f; echo "rc=$?"
