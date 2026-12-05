## pidof finds processes by name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; ./uqa 1000 & r=$!; sleep 0.2
echo "$p $q $r" | sed 's/ /,/g' | tr -d '\n'; echo
bb pidof uqa; echo "rc=$?"
kill $p $q $r; wait
EOS
## pidof lists in reverse order
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; sleep 0.2
bb pidof uqa | tr ' ' '\n' | wc -l
[ "$(bb pidof uqa)" = "$q $p" ] && echo reversed
kill $p $q; wait
EOS
## pidof no process returns 1
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pidof nosuchprocess; echo "rc=$?"
EOS
## pidof without names
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pidof; echo "rc=$?"
EOS
## pidof -s shows one pid
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; sleep 0.2
bb pidof -s uqa; echo "rc=$?"
kill $p $q; wait
EOS
## pidof -s with several names
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa; ln -s "$(command -v sleep)" uqb
./uqa 1000 & p=$!; ./uqb 1000 & q=$!; ./uqb 1000 & r=$!; sleep 0.2
bb pidof -s uqa uqb; echo "rc=$?"
kill $p $q $r; wait
EOS
## pidof several names
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa; ln -s "$(command -v sleep)" uqb
./uqa 1000 & p=$!; ./uqb 1000 & q=$!; sleep 0.2
bb pidof uqa uqb; echo "rc=$?"; bb pidof uqb uqa
kill $p $q; wait
EOS
## pidof with a missing name among several
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pidof nosuch uqa nosuch2; echo "rc=$?"
kill $p; wait
EOS
## pidof -o omits a pid
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; ./uqa 1000 & r=$!; sleep 0.2
bb pidof -o $q uqa; echo "rc=$?"
kill $p $q $r; wait
EOS
## pidof -o several
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; ./uqa 1000 & r=$!; sleep 0.2
bb pidof -o $q -o $r uqa; echo "rc=$?"
kill $p $q $r; wait
EOS
## pidof -o omitting all
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pidof -o $p uqa; echo "rc=$?"
kill $p; wait
EOS
## pidof -o %PPID omits the parent
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bash -c 'exec -a uqa sleep 1000' & q=$!
sleep 0.3
bb pidof uqa; bb pidof -o %PPID uqa; echo "rc=$?"
kill $p $q; wait
EOS
## pidof -o %PPID where the parent is shell
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pidof bash; echo "rc=$?"; bb pidof -o %PPID bash; echo "rc=$?"
EOS
## pidof -s -o
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; sleep 0.2
bb pidof -s -o $q uqa; echo "rc=$?"; bb pidof -s -o $p uqa; echo "rc=$?"
kill $p $q; wait
EOS
## pidof -o bad number
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pidof -o abc uqa; echo "rc=$?"
kill $p; wait
EOS
## pidof -o without argument
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pidof -o; echo "rc=$?"
EOS
## pidof with a path
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pidof "$(readlink -f /bin/sleep)"; echo "rc=$?"
kill $p; wait
EOS
## pidof with a script name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
printf '#!/bin/sh\nsleep 1000 & wait\n' > uqs.sh; chmod +x uqs.sh
./uqs.sh & p=$!; sleep 0.3
bb pidof uqs.sh; echo "rc=$?"
kill $p; wait
EOS
## pidof -x is not an option
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pidof -x sh; echo "rc=$?"
EOS
## pidof --help
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pidof --help; echo "rc=$?"
EOS
## pidof bad option
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb pidof -z sh; echo "rc=$?"
EOS
## pidof -s -o %PPID
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; sleep 0.2
bb pidof -s -o %PPID uqa; echo "rc=$?"
kill $p; wait
EOS
## pidof matches argv0 after exec -a
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bash -c 'exec -a uqargv0 sleep 1000' & p=$!; sleep 0.3
bb pidof uqargv0; echo "rc=$?"
kill $p; wait
EOS
## pidof outside a namespace finds this shell
bb pidof -s bash >/dev/null; echo "rc=$?"
## pidof prints a trailing newline only when found
bb pidof nosuchprocessname | od -c | head -2
