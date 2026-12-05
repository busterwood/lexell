## sum default BSD
printf 'hello world\n' > f; bb sum f; bb sum -r f
## sum stdin
printf 'hello world\n' | bb sum; printf 'hello world\n' | bb sum -; printf 'hello world\n' | bb sum -r
## sum -s SysV
printf 'hello world\n' > f; bb sum -s f; printf 'hello world\n' | bb sum -s; printf 'x' | bb sum -s -
## sum -s and -r: bsd wins
printf 'abc' > f; bb sum -sr f; bb sum -rs f; bb sum -s -r f
## sum multiple files names
printf 'abc' > a; printf 'defg' > b; bb sum a b; bb sum -r a b; bb sum -s a b
## sum empty file
: > f; bb sum f; bb sum -s f; bb sum f f
## sum block counts
head -c 1024 /dev/zero > f; bb sum f; head -c 1025 /dev/zero > f; bb sum f; bb sum -s f; head -c 512 /dev/zero > f; bb sum -s f; head -c 513 /dev/zero > f; bb sum -s f
## sum binary all bytes
od -An -tu1 -v /dev/null; for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb sum f; bb sum -s f
## sum rotation wraps
head -c 100000 /dev/urandom | tr '\0-\377' 'a-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za-za' > /dev/null; seq 1 100000 > f; bb sum f; bb sum -s f
## sum large file SysV fold
head -c 5000000 /dev/zero | tr '\0' '\377' > f; bb sum f; bb sum -s f
## sum missing file
printf 'abc' > f; bb sum nofile; echo "rc=$?"; bb sum f nofile f; echo "rc=$?"; bb sum -s nofile f; echo "rc=$?"
## sum directory
mkdir d; bb sum d; echo "rc=$?"; bb sum -s d; echo "rc=$?"
## sum bad option
bb sum -x; echo "rc=$?"
## sum --help
bb sum --help; echo "rc=$?"
## sum -- operand
printf 'abc' > ./-s; bb sum -- -s
## sum stdin dash among files
printf 'abc' > f; printf 'zz' | bb sum f - f
## sum to /dev/full
printf 'abc' > f; bb sum f > /dev/full; echo "rc=$?"
## sum options after operands
printf 'abc' > f; bb sum f -s
