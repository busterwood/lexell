## head default 10 lines
seq 1 30 > f; bb head f
## head stdin no operand
seq 1 30 | bb head
## head stdin dash
seq 1 30 | bb head -
## head -n N
seq 1 30 > f; bb head -n 3 f; bb head -n3 f; bb head -n 0 f; echo "rc=$?"
## head legacy -N
seq 1 30 > f; bb head -3 f; bb head -12 f | wc -l
## head legacy -N then more options
seq 1 30 > f; bb head -3 -q f; bb head -3 -n 2 f
## head -c bytes
printf 'abcdefghij\nklm' > f; bb head -c 5 f; echo "|"; bb head -c 0 f; bb head -c 100 f | od -c
## head -c with suffixes
seq 1 1000 > f; bb head -c 1k f | wc -c; bb head -c 1b f | wc -c; bb head -n 1k f | wc -l
## head -n -N all but last
seq 1 10 > f; bb head -n -3 f; bb head -n -0 f | wc -l; bb head -n -20 f | wc -l
## head -c -N all but last
printf 'abcdefghij' > f; bb head -c -3 f; echo "|"; bb head -c -0 f; echo "|"; bb head -c -20 f; echo "|"
## head -c then -n (c is sticky)
printf 'abcdefghij\nxyz\n' > f; bb head -c 5 -n 3 f; echo "|"; bb head -n 3 -c 5 f; echo "|"
## head -q -v
seq 1 3 > a; seq 4 6 > b; bb head -n1 a b; bb head -q -n1 a b; bb head -v -n1 a; bb head -qv -n1 a b; bb head -vq -n1 a b
## head several files headers
seq 1 3 > a; seq 4 6 > b; seq 7 9 > c; bb head -n2 a b c
## head headers with stdin
seq 1 3 > a; seq 4 6 | bb head -n2 a - a; bb head -v < a
## head missing file
seq 1 3 > a; bb head nofile a; echo "rc=$?"; bb head -n1 a nofile; echo "rc=$?"
## head directory operand
mkdir d; seq 1 3 > a; bb head d a; echo "rc=$?"
## head no final newline
printf 'a\nb\nc' > f; bb head -n 3 f | od -c; bb head -n 2 f | od -c; bb head -n -1 f | od -c
## head empty file
: > f; bb head f; echo "rc=$?"; bb head -c 5 f; bb head -n -1 f; bb head -c -1 f
## head long lines
printf '%0100000d\n%0100000d\nx\n' 1 2 > f; bb head -n 2 f | wc -c; bb head -n -1 f | wc -c
## head binary
printf '\000\001\n\377\000\n' > f; bb head -n 1 f | od -c; bb head -c 3 f | od -c
## head bad number
seq 1 3 > a; bb head -n x a; echo "rc=$?"; bb head -c 1x a; echo "rc=$?"; bb head -n '' a; echo "rc=$?"; bb head -n - a; echo "rc=$?"
## head negative number as legacy bad
seq 1 3 > a; bb head -n -x a; echo "rc=$?"
## head legacy bad suffix
seq 1 3 > a; bb head -1x a; echo "rc=$?"
## head bad option
bb head -x; echo "rc=$?"
## head -n missing argument
bb head -n; echo "rc=$?"; bb head -c; echo "rc=$?"
## head bad option after legacy
seq 1 3 > a; bb head -5 -x a; echo "rc=$?"
## head --help
bb head --help; echo "rc=$?"
## head -- then dash file
seq 1 3 > ./-n; bb head -- -n; bb head -n1 -- -n
## head options after operands (permutation)
seq 1 5 > a; bb head a -n 2; bb head a -n 2 a
## head huge count
seq 1 5 > a; bb head -n 99999999999999 a | wc -l; bb head -c 18446744073709551615 a | wc -c; bb head -n 18446744073709551616 a; echo "rc=$?"
## head too big negative count (just over INT_MAX/8: the reference then allocates and zeroes 2 GB, not 16)
seq 1 5 > a; bb head -n -268435456 a; echo "rc=$?"
## head stdin position left after reading
seq 1 100 > f; (bb head -n 2; bb head -n 1) < f
## head and cat share stdin
seq 1 100 > f; (bb head -n 3; bb cat) < f | wc -l
## head -c on a pipe stops early
yes | bb head -c 10 | od -c
## head -n on a pipe
yes abc | bb head -n 2
## head closed pipe output
seq 1 100000 > f; bb head -n 100000 f | bb head -n 1
## head to /dev/full
seq 1 10 > f; bb head -n 3 f > /dev/full; echo "rc=$?"
## head unreadable file
seq 1 3 > a; touch u; chmod 000 u; bb head u a; echo "rc=$?"; chmod 644 u
## head -n with plus sign
seq 1 5 > a; bb head -n +2 a; echo "rc=$?"
## head -qn1 clustered
seq 1 3 > a; seq 4 6 > b; bb head -qn1 a b; bb head -n1q a b; echo "rc=$?"
## head repeated -n last wins
seq 1 9 > a; bb head -n 2 -n 4 a
## head -c 1m big
seq 1 400000 > f; bb head -c 1m f | wc -c; bb head -c -1m f | wc -c
