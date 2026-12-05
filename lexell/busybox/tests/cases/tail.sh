## tail default 10 lines
seq 1 30 > f; bb tail f
## tail stdin from pipe
seq 1 30 | bb tail
## tail stdin from file
seq 1 30 > f; bb tail < f
## tail stdin dash
seq 1 30 | bb tail -
## tail -n N
seq 1 30 > f; bb tail -n 3 f; bb tail -n3 f; bb tail -n 0 f; echo "rc=$?"
## tail -n N on pipe
seq 1 30 | bb tail -n 3; seq 1 30 | bb tail -n 0; seq 1 30 | bb tail -n 100 | wc -l
## tail legacy -N and +N
seq 1 30 > f; bb tail -3 f; bb tail +28 f; bb tail -3 -n 1 f
## tail legacy on pipe
seq 1 30 | bb tail -2; seq 1 30 | bb tail +29
## tail -n +N from top
seq 1 10 > f; bb tail -n +8 f; bb tail -n +1 f | wc -l; bb tail -n +0 f | wc -l; bb tail -n +20 f; echo "rc=$?"
## tail -n +N on pipe
seq 1 10 | bb tail -n +8; seq 1 10 | bb tail -n +11; echo "rc=$?"
## tail -n -N is the same as -n N
seq 1 10 > f; bb tail -n -3 f
## tail -c bytes
printf 'abcdefghij\nklm' > f; bb tail -c 5 f; echo "|"; bb tail -c 0 f; echo "|"; bb tail -c 100 f | od -c
## tail -c on pipe
printf 'abcdefghij\nklm' | bb tail -c 5; echo "|"; printf 'abcdefghij' | bb tail -c 100; echo "|"; printf 'abc' | bb tail -c 0; echo "|"
## tail -c +N
printf 'abcdefghij' > f; bb tail -c +4 f; echo "|"; bb tail -c +1 f; echo "|"; bb tail -c +0 f; echo "|"; bb tail -c +11 f; echo "|"; bb tail -c +100 f; echo "|"
## tail -c +N on pipe
printf 'abcdefghij' | bb tail -c +4; echo "|"; printf 'abcdefghij' | bb tail -c +11; echo "|"
## tail with suffixes
seq 1 1000 > f; bb tail -c 1k f | wc -c; bb tail -c 1b f | wc -c; bb tail -n 1k f | wc -l; bb tail -c +1k f | wc -c
## tail no final newline
printf 'a\nb\nc' > f; bb tail -n 2 f | od -c; bb tail -n 1 f | od -c; bb tail -n 3 f | od -c; bb tail -n 4 f | od -c
## tail no final newline on pipe
printf 'a\nb\nc' | bb tail -n 2 | od -c; printf 'a\nb\nc' | bb tail -n 1 | od -c
## tail empty file
: > f; bb tail f; echo "rc=$?"; bb tail -c 5 f; bb tail -n +1 f; bb tail -c +1 f
## tail empty input
bb tail < /dev/null; printf '' | bb tail; printf '' | bb tail -c 3
## tail single newline
printf '\n' > f; bb tail -n 1 f | od -c; printf '\n\n\n' | bb tail -n 2 | od -c
## tail long lines
printf '%0100000d\n%0100000d\nx\n' 1 2 > f; bb tail -n 2 f | wc -c; bb tail -n 2 < f | wc -c; cat f | bb tail -n 2 | wc -c
## tail more than a buffer of lines
seq 1 100000 > f; bb tail -n 5 f; seq 1 100000 | bb tail -n 5; seq 1 100000 | bb tail -n 20000 | md5sum; bb tail -n 20000 f | md5sum
## tail lines count bigger than file on pipe in big input
seq 1 100000 | bb tail -n 200000 | md5sum
## tail binary
printf '\000\001\n\377\000\n\002' > f; bb tail -n 2 f | od -c; bb tail -c 3 f | od -c
## tail several files headers
seq 1 3 > a; seq 4 6 > b; seq 7 9 > c; bb tail -n2 a b c
## tail -q -v
seq 1 3 > a; seq 4 6 > b; bb tail -n1 a b; bb tail -q -n1 a b; bb tail -v -n1 a; bb tail -qv -n1 a b; bb tail -vq -n1 a b
## tail headers with stdin
seq 1 3 > a; seq 4 6 | bb tail -n2 a - a; bb tail -v < a
## tail missing file
seq 1 3 > a; bb tail nofile a; echo "rc=$?"; bb tail -n1 a nofile; echo "rc=$?"; bb tail nofile; echo "rc=$?"
## tail directory operand
mkdir d; seq 1 3 > a; bb tail d a; echo "rc=$?"
## tail bad number
seq 1 3 > a; bb tail -n x a; echo "rc=$?"; bb tail -c 1x a; echo "rc=$?"; bb tail -n '' a; echo "rc=$?"; bb tail -n - a; echo "rc=$?"; bb tail -n +x a; echo "rc=$?"
## tail legacy bad
seq 1 3 > a; bb tail -1x a; echo "rc=$?"; bb tail +1x a; echo "rc=$?"
## tail bad option
bb tail -x; echo "rc=$?"
## tail -n missing argument
bb tail -n; echo "rc=$?"; bb tail -s; echo "rc=$?"
## tail bad option after legacy
seq 1 3 > a; bb tail -5 -x a; echo "rc=$?"
## tail --help
bb tail --help; echo "rc=$?"
## tail -- then dash file
seq 1 3 > ./-n; bb tail -- -n; bb tail -n1 -- -n
## tail options after operands (permutation)
seq 1 5 > a; bb tail a -n 2; bb tail a -n 2 a
## tail -s bad
seq 1 3 > a; bb tail -s x a; echo "rc=$?"; bb tail -s -1 a; echo "rc=$?"
## tail -f with timeout on a pipe does not follow
seq 1 3 | bb tail -f -n 2
## tail -f stdin from file stops via timeout
seq 1 3 > f; timeout 1.5 bb tail -f -n 2 < f; echo "rc=$?"
## tail -f file stops via timeout
seq 1 5 > f; timeout 1.5 bb tail -f -n 2 f; echo "rc=$?"
## tail -f picks up appended data
seq 1 3 > f; (sleep 0.5; echo four >> f; sleep 0.5; echo five >> f) & timeout 2.5 bb tail -f -n 1 f; echo "rc=$?"; wait
## tail -f with s 0.. integer period
seq 1 3 > f; (sleep 0.3; echo four >> f) & timeout 2.5 bb tail -f -s 1 -n 1 f; echo "rc=$?"; wait
## tail -f two files headers
seq 1 2 > a; seq 3 4 > b; (sleep 0.5; echo x >> a; sleep 1.2; echo y >> b; sleep 1.2; echo z >> a) & timeout 4.5 bb tail -f -n 1 a b; echo "rc=$?"; wait
## tail -f truncated file restarts
seq 1 5 > f; (sleep 0.5; echo new > f) & timeout 2.5 bb tail -f -n 1 f; echo "rc=$?"; wait
## tail -F follows a file created later
(sleep 0.5; echo hello > f) & timeout 2.5 bb tail -F f 2>&1; echo "rc=$?"; wait
## tail -F with replaced file
seq 1 3 > f; (sleep 0.5; echo repl > g; mv g f) & timeout 3 bb tail -F -n 1 f 2>&1; echo "rc=$?"; wait
## tail -F with deleted file
seq 1 3 > f; (sleep 0.5; rm f) & timeout 2.5 bb tail -F -n 1 f 2>&1; echo "rc=$?"; wait
## tail -F missing file
timeout 1.5 bb tail -F nofile 2>&1; echo "rc=$?"
## tail -f missing file with good file
seq 1 3 > a; timeout 1.5 bb tail -f nofile a 2>&1; echo "rc=$?"
## tail to /dev/full
seq 1 10 > f; bb tail -n 3 f > /dev/full; echo "rc=$?"
## tail to closed stdout
seq 1 10 > f; bb tail -n 3 f >&-; echo "rc=$?"
## tail unreadable file
seq 1 3 > a; touch u; chmod 000 u; bb tail u a; echo "rc=$?"; chmod 644 u
## tail repeated -n last wins
seq 1 9 > a; bb tail -n 2 -n 4 a
## tail -c and -n both (n wins for count)
seq 1 9 > a; bb tail -c 3 -n 2 a | od -c; bb tail -n 2 -c 3 a | od -c
## tail -c from top with big count crossing buffers
seq 1 100000 > f; bb tail -c +300000 f | md5sum; seq 1 100000 | bb tail -c +300000 | md5sum; seq 1 100000 | bb tail -n +99990
## tail -c large from pipe
seq 1 100000 | bb tail -c 100000 | md5sum; seq 1 100000 | bb tail -c 9000 | md5sum
## tail with huge count
seq 1 5 > a; bb tail -n 4294967296 a; echo "rc=$?"; bb tail -n 4294967295k a; echo "rc=$?"; bb tail -n 99999999999999999999 a; echo "rc=$?"; bb tail -n 2000000k a | wc -l
## tail /proc file
bb tail -n 1 /proc/self/comm | od -c | head -2
## tail file with CRs
printf 'a\r\nb\r\nc\r\n' > f; bb tail -n 2 f | od -c
## tail negative option cluster
seq 1 5 > a; bb tail -qn2 a; bb tail -vn2 a
