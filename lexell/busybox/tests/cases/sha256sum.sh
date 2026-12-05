## sha256sum file
printf 'hello world\n' > f; bb sha256sum f
## sha256sum stdin
printf 'hello world\n' | bb sha256sum; printf 'hello world\n' | bb sha256sum -
## sha256sum empty
: > f; bb sha256sum f; bb sha256sum < f
## sha256sum abc
printf 'abc' | bb sha256sum; printf 'The quick brown fox jumps over the lazy dog' | bb sha256sum
## sha256sum block boundaries
for n in 0 1 2 54 55 56 57 63 64 65 111 112 113 119 120 121 127 128 129 135 136 137 143 144 145 199 200 201 255 256 257; do head -c $n /dev/zero | tr '\0' 'x' > f$n; bb sha256sum f$n; done
## sha256sum binary bytes
for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb sha256sum f
## sha256sum large
seq 1 200000 > f; bb sha256sum f; head -c 3000000 /dev/zero > g; bb sha256sum g
## sha256sum several files
printf 'a' > a; printf 'b' > b; bb sha256sum a b; bb sha256sum a - b < a
## sha256sum -b binary mode
printf 'a' > a; bb sha256sum -b a; bb sha256sum -bt a; bb sha256sum -tb a; bb sha256sum -t a
## sha256sum missing file
printf 'a' > a; bb sha256sum nofile; echo "rc=$?"; bb sha256sum a nofile a; echo "rc=$?"
## sha256sum directory
mkdir d; bb sha256sum d; echo "rc=$?"
## sha256sum -c check ok
printf 'a' > a; printf 'b' > b; bb sha256sum a b > sums; bb sha256sum -c sums; echo "rc=$?"
## sha256sum -c check failed
printf 'a' > a; printf 'b' > b; bb sha256sum a b > sums; printf 'changed' > a; bb sha256sum -c sums; echo "rc=$?"
## sha256sum -c check from stdin
printf 'a' > a; bb sha256sum a | bb sha256sum -c; bb sha256sum a | bb sha256sum -c -; echo "rc=$?"
## sha256sum -c missing files listed
printf 'a' > a; bb sha256sum a > sums; rm a; bb sha256sum -c sums; echo "rc=$?"
## sha256sum -c -s silent
printf 'a' > a; printf 'b' > b; bb sha256sum a b > sums; bb sha256sum -cs sums; echo "rc=$?"; printf 'x' > a; bb sha256sum -cs sums; echo "rc=$?"
## sha256sum -c -w warn
printf 'a' > a; (bb sha256sum a; echo "garbage"; echo "nospacehere") > sums; bb sha256sum -cw sums; echo "rc=$?"; bb sha256sum -c sums; echo "rc=$?"
## sha256sum -s without -c
printf 'a' > a; bb sha256sum -s a; echo "rc=$?"; bb sha256sum -w a; echo "rc=$?"
## sha256sum -c empty list
: > sums; bb sha256sum -c sums; echo "rc=$?"
## sha256sum -c binary indicator and single space
printf 'a' > a; h=$(bb sha256sum a | cut -d' ' -f1); echo "$h *a" | bb sha256sum -c; echo "$h a" | bb sha256sum -c; echo "$h  a" | bb sha256sum -c; echo "rc=$?"
## sha256sum -c uppercase digest accepted
printf 'a' > a; bb sha256sum a | tr a-f A-F | sed 's/ A$/ a/' > sums; bb sha256sum -c sums; echo "rc=$?"
## sha256sum -c filenames with spaces
printf 'a' > 'x y'; bb sha256sum 'x y' > sums; bb sha256sum -c sums; echo "rc=$?"
## sha256sum -c missing sums file
bb sha256sum -c nosums; echo "rc=$?"
## sha256sum -c multiple sum files
printf 'a' > a; bb sha256sum a > s1; bb sha256sum a > s2; bb sha256sum -c s1 s2; echo "rc=$?"
## sha256sum bad option
bb sha256sum -x; echo "rc=$?"
## sha256sum --help
bb sha256sum --help; echo "rc=$?"
## sha256sum -- operand
printf 'a' > ./-b; bb sha256sum -- -b
## sha256sum to /dev/full
printf 'a' > a; bb sha256sum a > /dev/full; echo "rc=$?"
