## md5sum file
printf 'hello world\n' > f; bb md5sum f
## md5sum stdin
printf 'hello world\n' | bb md5sum; printf 'hello world\n' | bb md5sum -
## md5sum empty
: > f; bb md5sum f; bb md5sum < f
## md5sum abc
printf 'abc' | bb md5sum; printf 'The quick brown fox jumps over the lazy dog' | bb md5sum
## md5sum block boundaries
for n in 0 1 2 54 55 56 57 63 64 65 111 112 113 119 120 121 127 128 129 135 136 137 143 144 145 199 200 201 255 256 257; do head -c $n /dev/zero | tr '\0' 'x' > f$n; bb md5sum f$n; done
## md5sum binary bytes
for i in $(seq 0 255); do printf "\\$(printf %03o $i)"; done > f; bb md5sum f
## md5sum large
seq 1 200000 > f; bb md5sum f; head -c 3000000 /dev/zero > g; bb md5sum g
## md5sum several files
printf 'a' > a; printf 'b' > b; bb md5sum a b; bb md5sum a - b < a
## md5sum -b binary mode
printf 'a' > a; bb md5sum -b a; bb md5sum -bt a; bb md5sum -tb a; bb md5sum -t a
## md5sum missing file
printf 'a' > a; bb md5sum nofile; echo "rc=$?"; bb md5sum a nofile a; echo "rc=$?"
## md5sum directory
mkdir d; bb md5sum d; echo "rc=$?"
## md5sum -c check ok
printf 'a' > a; printf 'b' > b; bb md5sum a b > sums; bb md5sum -c sums; echo "rc=$?"
## md5sum -c check failed
printf 'a' > a; printf 'b' > b; bb md5sum a b > sums; printf 'changed' > a; bb md5sum -c sums; echo "rc=$?"
## md5sum -c check from stdin
printf 'a' > a; bb md5sum a | bb md5sum -c; bb md5sum a | bb md5sum -c -; echo "rc=$?"
## md5sum -c missing files listed
printf 'a' > a; bb md5sum a > sums; rm a; bb md5sum -c sums; echo "rc=$?"
## md5sum -c -s silent
printf 'a' > a; printf 'b' > b; bb md5sum a b > sums; bb md5sum -cs sums; echo "rc=$?"; printf 'x' > a; bb md5sum -cs sums; echo "rc=$?"
## md5sum -c -w warn
printf 'a' > a; (bb md5sum a; echo "garbage"; echo "nospacehere") > sums; bb md5sum -cw sums; echo "rc=$?"; bb md5sum -c sums; echo "rc=$?"
## md5sum -s without -c
printf 'a' > a; bb md5sum -s a; echo "rc=$?"; bb md5sum -w a; echo "rc=$?"
## md5sum -c empty list
: > sums; bb md5sum -c sums; echo "rc=$?"
## md5sum -c binary indicator and single space
printf 'a' > a; h=$(bb md5sum a | cut -d' ' -f1); echo "$h *a" | bb md5sum -c; echo "$h a" | bb md5sum -c; echo "$h  a" | bb md5sum -c; echo "rc=$?"
## md5sum -c uppercase digest accepted
printf 'a' > a; bb md5sum a | tr a-f A-F | sed 's/ A$/ a/' > sums; bb md5sum -c sums; echo "rc=$?"
## md5sum -c filenames with spaces
printf 'a' > 'x y'; bb md5sum 'x y' > sums; bb md5sum -c sums; echo "rc=$?"
## md5sum -c missing sums file
bb md5sum -c nosums; echo "rc=$?"
## md5sum -c multiple sum files
printf 'a' > a; bb md5sum a > s1; bb md5sum a > s2; bb md5sum -c s1 s2; echo "rc=$?"
## md5sum bad option
bb md5sum -x; echo "rc=$?"
## md5sum --help
bb md5sum --help; echo "rc=$?"
## md5sum -- operand
printf 'a' > ./-b; bb md5sum -- -b
## md5sum to /dev/full
printf 'a' > a; bb md5sum a > /dev/full; echo "rc=$?"
