## sha384sum file
printf 'hello world\n' > f; bb sha384sum f
## sha384sum stdin
printf 'hello world\n' | bb sha384sum; printf 'hello world\n' | bb sha384sum -
## sha384sum empty
: > f; bb sha384sum f; bb sha384sum < f
## sha384sum abc
printf 'abc' | bb sha384sum; printf 'The quick brown fox jumps over the lazy dog' | bb sha384sum
## sha384sum block boundaries
for n in 0 1 2 54 55 56 57 63 64 65 111 112 113 119 120 121 127 128 129 135 136 137 143 144 145 199 200 201 255 256 257; do head -c $n /dev/zero | tr '\0' 'x' > f$n; bb sha384sum f$n; done
## sha384sum binary bytes
for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb sha384sum f
## sha384sum large
seq 1 200000 > f; bb sha384sum f; head -c 3000000 /dev/zero > g; bb sha384sum g
## sha384sum several files
printf 'a' > a; printf 'b' > b; bb sha384sum a b; bb sha384sum a - b < a
## sha384sum -b binary mode
printf 'a' > a; bb sha384sum -b a; bb sha384sum -bt a; bb sha384sum -tb a; bb sha384sum -t a
## sha384sum missing file
printf 'a' > a; bb sha384sum nofile; echo "rc=$?"; bb sha384sum a nofile a; echo "rc=$?"
## sha384sum directory
mkdir d; bb sha384sum d; echo "rc=$?"
## sha384sum -c check ok
printf 'a' > a; printf 'b' > b; bb sha384sum a b > sums; bb sha384sum -c sums; echo "rc=$?"
## sha384sum -c check failed
printf 'a' > a; printf 'b' > b; bb sha384sum a b > sums; printf 'changed' > a; bb sha384sum -c sums; echo "rc=$?"
## sha384sum -c check from stdin
printf 'a' > a; bb sha384sum a | bb sha384sum -c; bb sha384sum a | bb sha384sum -c -; echo "rc=$?"
## sha384sum -c missing files listed
printf 'a' > a; bb sha384sum a > sums; rm a; bb sha384sum -c sums; echo "rc=$?"
## sha384sum -c -s silent
printf 'a' > a; printf 'b' > b; bb sha384sum a b > sums; bb sha384sum -cs sums; echo "rc=$?"; printf 'x' > a; bb sha384sum -cs sums; echo "rc=$?"
## sha384sum -c -w warn
printf 'a' > a; (bb sha384sum a; echo "garbage"; echo "nospacehere") > sums; bb sha384sum -cw sums; echo "rc=$?"; bb sha384sum -c sums; echo "rc=$?"
## sha384sum -s without -c
printf 'a' > a; bb sha384sum -s a; echo "rc=$?"; bb sha384sum -w a; echo "rc=$?"
## sha384sum -c empty list
: > sums; bb sha384sum -c sums; echo "rc=$?"
## sha384sum -c binary indicator and single space
printf 'a' > a; h=$(bb sha384sum a | cut -d' ' -f1); echo "$h *a" | bb sha384sum -c; echo "$h a" | bb sha384sum -c; echo "$h  a" | bb sha384sum -c; echo "rc=$?"
## sha384sum -c uppercase digest accepted
printf 'a' > a; bb sha384sum a | tr a-f A-F | sed 's/ A$/ a/' > sums; bb sha384sum -c sums; echo "rc=$?"
## sha384sum -c filenames with spaces
printf 'a' > 'x y'; bb sha384sum 'x y' > sums; bb sha384sum -c sums; echo "rc=$?"
## sha384sum -c missing sums file
bb sha384sum -c nosums; echo "rc=$?"
## sha384sum -c multiple sum files
printf 'a' > a; bb sha384sum a > s1; bb sha384sum a > s2; bb sha384sum -c s1 s2; echo "rc=$?"
## sha384sum bad option
bb sha384sum -x; echo "rc=$?"
## sha384sum --help
bb sha384sum --help; echo "rc=$?"
## sha384sum -- operand
printf 'a' > ./-b; bb sha384sum -- -b
## sha384sum to /dev/full
printf 'a' > a; bb sha384sum a > /dev/full; echo "rc=$?"
