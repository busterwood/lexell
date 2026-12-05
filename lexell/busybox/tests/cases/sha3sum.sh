## sha3sum file
printf 'hello world\n' > f; bb sha3sum f
## sha3sum stdin
printf 'hello world\n' | bb sha3sum; printf 'hello world\n' | bb sha3sum -
## sha3sum empty
: > f; bb sha3sum f; bb sha3sum < f
## sha3sum abc
printf 'abc' | bb sha3sum; printf 'The quick brown fox jumps over the lazy dog' | bb sha3sum
## sha3sum block boundaries
for n in 0 1 2 54 55 56 57 63 64 65 111 112 113 119 120 121 127 128 129 135 136 137 143 144 145 199 200 201 255 256 257; do head -c $n /dev/zero | tr '\0' 'x' > f$n; bb sha3sum f$n; done
## sha3sum binary bytes
for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb sha3sum f
## sha3sum large
seq 1 200000 > f; bb sha3sum f; head -c 3000000 /dev/zero > g; bb sha3sum g
## sha3sum several files
printf 'a' > a; printf 'b' > b; bb sha3sum a b; bb sha3sum a - b < a
## sha3sum -b binary mode
printf 'a' > a; bb sha3sum -b a; bb sha3sum -bt a; bb sha3sum -tb a; bb sha3sum -t a
## sha3sum missing file
printf 'a' > a; bb sha3sum nofile; echo "rc=$?"; bb sha3sum a nofile a; echo "rc=$?"
## sha3sum directory
mkdir d; bb sha3sum d; echo "rc=$?"
## sha3sum -c check ok
printf 'a' > a; printf 'b' > b; bb sha3sum a b > sums; bb sha3sum -c sums; echo "rc=$?"
## sha3sum -c check failed
printf 'a' > a; printf 'b' > b; bb sha3sum a b > sums; printf 'changed' > a; bb sha3sum -c sums; echo "rc=$?"
## sha3sum -c check from stdin
printf 'a' > a; bb sha3sum a | bb sha3sum -c; bb sha3sum a | bb sha3sum -c -; echo "rc=$?"
## sha3sum -c missing files listed
printf 'a' > a; bb sha3sum a > sums; rm a; bb sha3sum -c sums; echo "rc=$?"
## sha3sum -c -s silent
printf 'a' > a; printf 'b' > b; bb sha3sum a b > sums; bb sha3sum -cs sums; echo "rc=$?"; printf 'x' > a; bb sha3sum -cs sums; echo "rc=$?"
## sha3sum -c -w warn
printf 'a' > a; (bb sha3sum a; echo "garbage"; echo "nospacehere") > sums; bb sha3sum -cw sums; echo "rc=$?"; bb sha3sum -c sums; echo "rc=$?"
## sha3sum -s without -c
printf 'a' > a; bb sha3sum -s a; echo "rc=$?"; bb sha3sum -w a; echo "rc=$?"
## sha3sum -c empty list
: > sums; bb sha3sum -c sums; echo "rc=$?"
## sha3sum -c binary indicator and single space
printf 'a' > a; h=$(bb sha3sum a | cut -d' ' -f1); echo "$h *a" | bb sha3sum -c; echo "$h a" | bb sha3sum -c; echo "$h  a" | bb sha3sum -c; echo "rc=$?"
## sha3sum -c uppercase digest accepted
printf 'a' > a; bb sha3sum a | tr a-f A-F | sed 's/ A$/ a/' > sums; bb sha3sum -c sums; echo "rc=$?"
## sha3sum -c filenames with spaces
printf 'a' > 'x y'; bb sha3sum 'x y' > sums; bb sha3sum -c sums; echo "rc=$?"
## sha3sum -c missing sums file
bb sha3sum -c nosums; echo "rc=$?"
## sha3sum -c multiple sum files
printf 'a' > a; bb sha3sum a > s1; bb sha3sum a > s2; bb sha3sum -c s1 s2; echo "rc=$?"
## sha3sum bad option
bb sha3sum -x; echo "rc=$?"
## sha3sum --help
bb sha3sum --help; echo "rc=$?"
## sha3sum -- operand
printf 'a' > ./-b; bb sha3sum -- -b
## sha3sum to /dev/full
printf 'a' > a; bb sha3sum a > /dev/full; echo "rc=$?"
## sha3sum -a widths
printf 'abc' > f; for w in 224 256 384 512 32 64 96 128 160 192 480 768; do bb sha3sum -a $w f; done
## sha3sum -a bad widths
printf 'abc' > f; bb sha3sum -a 0 f; echo "rc=$?"; bb sha3sum -a 800 f; echo "rc=$?"; bb sha3sum -a 100 f; echo "rc=$?"; bb sha3sum -a 1600 f; echo "rc=$?"; bb sha3sum -a x f; echo "rc=$?"; bb sha3sum -a -5 f; echo "rc=$?"; bb sha3sum -a f; echo "rc=$?"
## sha3sum -a width with large input
seq 1 100000 > f; for w in 224 256 384 512; do bb sha3sum -a $w f; done
## sha3sum -a with -c
printf 'abc' > a; bb sha3sum -a 256 a > sums; bb sha3sum -a 256 -c sums; echo "rc=$?"; bb sha3sum -c sums; echo "rc=$?"
## sha3sum -a is not accepted by md5sum
printf 'abc' > f; bb md5sum -a 256 f; echo "rc=$?"
