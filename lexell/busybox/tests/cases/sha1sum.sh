## sha1sum file
printf 'hello world\n' > f; bb sha1sum f
## sha1sum stdin
printf 'hello world\n' | bb sha1sum; printf 'hello world\n' | bb sha1sum -
## sha1sum empty
: > f; bb sha1sum f; bb sha1sum < f
## sha1sum abc
printf 'abc' | bb sha1sum; printf 'The quick brown fox jumps over the lazy dog' | bb sha1sum
## sha1sum block boundaries
for n in 0 1 2 54 55 56 57 63 64 65 111 112 113 119 120 121 127 128 129 135 136 137 143 144 145 199 200 201 255 256 257; do head -c $n /dev/zero | tr '\0' 'x' > f$n; bb sha1sum f$n; done
## sha1sum binary bytes
for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb sha1sum f
## sha1sum large
seq 1 200000 > f; bb sha1sum f; head -c 3000000 /dev/zero > g; bb sha1sum g
## sha1sum several files
printf 'a' > a; printf 'b' > b; bb sha1sum a b; bb sha1sum a - b < a
## sha1sum -b binary mode
printf 'a' > a; bb sha1sum -b a; bb sha1sum -bt a; bb sha1sum -tb a; bb sha1sum -t a
## sha1sum missing file
printf 'a' > a; bb sha1sum nofile; echo "rc=$?"; bb sha1sum a nofile a; echo "rc=$?"
## sha1sum directory
mkdir d; bb sha1sum d; echo "rc=$?"
## sha1sum -c check ok
printf 'a' > a; printf 'b' > b; bb sha1sum a b > sums; bb sha1sum -c sums; echo "rc=$?"
## sha1sum -c check failed
printf 'a' > a; printf 'b' > b; bb sha1sum a b > sums; printf 'changed' > a; bb sha1sum -c sums; echo "rc=$?"
## sha1sum -c check from stdin
printf 'a' > a; bb sha1sum a | bb sha1sum -c; bb sha1sum a | bb sha1sum -c -; echo "rc=$?"
## sha1sum -c missing files listed
printf 'a' > a; bb sha1sum a > sums; rm a; bb sha1sum -c sums; echo "rc=$?"
## sha1sum -c -s silent
printf 'a' > a; printf 'b' > b; bb sha1sum a b > sums; bb sha1sum -cs sums; echo "rc=$?"; printf 'x' > a; bb sha1sum -cs sums; echo "rc=$?"
## sha1sum -c -w warn
printf 'a' > a; (bb sha1sum a; echo "garbage"; echo "nospacehere") > sums; bb sha1sum -cw sums; echo "rc=$?"; bb sha1sum -c sums; echo "rc=$?"
## sha1sum -s without -c
printf 'a' > a; bb sha1sum -s a; echo "rc=$?"; bb sha1sum -w a; echo "rc=$?"
## sha1sum -c empty list
: > sums; bb sha1sum -c sums; echo "rc=$?"
## sha1sum -c binary indicator and single space
printf 'a' > a; h=$(bb sha1sum a | cut -d' ' -f1); echo "$h *a" | bb sha1sum -c; echo "$h a" | bb sha1sum -c; echo "$h  a" | bb sha1sum -c; echo "rc=$?"
## sha1sum -c uppercase digest accepted
printf 'a' > a; bb sha1sum a | tr a-f A-F | sed 's/ A$/ a/' > sums; bb sha1sum -c sums; echo "rc=$?"
## sha1sum -c filenames with spaces
printf 'a' > 'x y'; bb sha1sum 'x y' > sums; bb sha1sum -c sums; echo "rc=$?"
## sha1sum -c missing sums file
bb sha1sum -c nosums; echo "rc=$?"
## sha1sum -c multiple sum files
printf 'a' > a; bb sha1sum a > s1; bb sha1sum a > s2; bb sha1sum -c s1 s2; echo "rc=$?"
## sha1sum bad option
bb sha1sum -x; echo "rc=$?"
## sha1sum --help
bb sha1sum --help; echo "rc=$?"
## sha1sum -- operand
printf 'a' > ./-b; bb sha1sum -- -b
## sha1sum to /dev/full
printf 'a' > a; bb sha1sum a > /dev/full; echo "rc=$?"
