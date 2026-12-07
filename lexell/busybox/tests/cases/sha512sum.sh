## sha512sum file
printf 'hello world\n' > f; bb sha512sum f
## sha512sum stdin
printf 'hello world\n' | bb sha512sum; printf 'hello world\n' | bb sha512sum -
## sha512sum empty
: > f; bb sha512sum f; bb sha512sum < f
## sha512sum abc
printf 'abc' | bb sha512sum; printf 'The quick brown fox jumps over the lazy dog' | bb sha512sum
## sha512sum block boundaries
for n in 0 1 2 54 55 56 57 63 64 65 111 112 113 119 120 121 127 128 129 135 136 137 143 144 145 199 200 201 255 256 257; do head -c $n /dev/zero | tr '\0' 'x' > f$n; bb sha512sum f$n; done
## sha512sum binary bytes
for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb sha512sum f
## sha512sum large
seq 1 200000 > f; bb sha512sum f; head -c 3000000 /dev/zero > g; bb sha512sum g
## sha512sum several files
printf 'a' > a; printf 'b' > b; bb sha512sum a b; bb sha512sum a - b < a
## sha512sum -b binary mode
printf 'a' > a; bb sha512sum -b a; bb sha512sum -bt a; bb sha512sum -tb a; bb sha512sum -t a
## sha512sum missing file
printf 'a' > a; bb sha512sum nofile; echo "rc=$?"; bb sha512sum a nofile a; echo "rc=$?"
## sha512sum directory
mkdir d; bb sha512sum d; echo "rc=$?"
## sha512sum -c check ok
printf 'a' > a; printf 'b' > b; bb sha512sum a b > sums; bb sha512sum -c sums; echo "rc=$?"
## sha512sum -c check failed
printf 'a' > a; printf 'b' > b; bb sha512sum a b > sums; printf 'changed' > a; bb sha512sum -c sums; echo "rc=$?"
## sha512sum -c check from stdin
printf 'a' > a; bb sha512sum a | bb sha512sum -c; bb sha512sum a | bb sha512sum -c -; echo "rc=$?"
## sha512sum -c missing files listed
printf 'a' > a; bb sha512sum a > sums; rm a; bb sha512sum -c sums; echo "rc=$?"
## sha512sum -c -s silent
printf 'a' > a; printf 'b' > b; bb sha512sum a b > sums; bb sha512sum -cs sums; echo "rc=$?"; printf 'x' > a; bb sha512sum -cs sums; echo "rc=$?"
## sha512sum -c -w warn
printf 'a' > a; (bb sha512sum a; echo "garbage"; echo "nospacehere") > sums; bb sha512sum -cw sums; echo "rc=$?"; bb sha512sum -c sums; echo "rc=$?"
## sha512sum -s without -c
printf 'a' > a; bb sha512sum -s a; echo "rc=$?"; bb sha512sum -w a; echo "rc=$?"
## sha512sum -c empty list
: > sums; bb sha512sum -c sums; echo "rc=$?"
## sha512sum -c binary indicator and single space
printf 'a' > a; h=$(bb sha512sum a | cut -d' ' -f1); echo "$h *a" | bb sha512sum -c; echo "$h a" | bb sha512sum -c; echo "$h  a" | bb sha512sum -c; echo "rc=$?"
## sha512sum -c uppercase digest accepted
printf 'a' > a; bb sha512sum a | tr a-f A-F | sed 's/ A$/ a/' > sums; bb sha512sum -c sums; echo "rc=$?"
## sha512sum -c filenames with spaces
printf 'a' > 'x y'; bb sha512sum 'x y' > sums; bb sha512sum -c sums; echo "rc=$?"
## sha512sum -c missing sums file
bb sha512sum -c nosums; echo "rc=$?"
## sha512sum -c multiple sum files
printf 'a' > a; bb sha512sum a > s1; bb sha512sum a > s2; bb sha512sum -c s1 s2; echo "rc=$?"
## sha512sum bad option
bb sha512sum -x; echo "rc=$?"
## sha512sum --help
bb sha512sum --help; echo "rc=$?"
## sha512sum -- operand
printf 'a' > ./-b; bb sha512sum -- -b
## sha512sum to /dev/full
printf 'a' > a; bb sha512sum a > /dev/full; echo "rc=$?"
