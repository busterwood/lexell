## killall kills processes by name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqa
./uqa 1000 & p=$!; ./uqa 1000 & q=$!; ./uqa 1000 & r=$!; sleep 0.2
bb killall uqa; echo "rc=$?"
wait $p; echo "p=$?"; wait $q; echo "q=$?"; wait $r; echo "r=$?"
EOS
## killall unknown name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall nosuchproc; echo "rc=$?"
EOS
## killall -q unknown name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall -q nosuchproc; echo "rc=$?"
EOS
## killall several unknown names count as errors
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall nosuch1 nosuch2 nosuch3; echo "rc=$?"
EOS
## killall -q several names
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall -q nosuch1 nosuch2; echo "rc=$?"
EOS
## killall counts only the failures
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqb
./uqb 1000 & p=$!; sleep 0.2
bb killall nosuch1 uqb nosuch2; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall -9
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqc
./uqc 1000 & p=$!; sleep 0.2
bb killall -9 uqc; wait $p; echo "p=$?"
EOS
## killall -KILL
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqc
./uqc 1000 & p=$!; sleep 0.2
bb killall -KILL uqc; wait $p; echo "p=$?"
EOS
## killall -SIGHUP
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqc
./uqc 1000 & p=$!; sleep 0.2
bb killall -SIGHUP uqc; wait $p; echo "p=$?"
EOS
## killall -s USR1
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqc
./uqc 1000 & p=$!; sleep 0.2
bb killall -s USR1 uqc; wait $p; echo "p=$?"
EOS
## killall -sTERM attached
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqc
./uqc 1000 & p=$!; sleep 0.2
bb killall -sTERM uqc; wait $p; echo "p=$?"
EOS
## killall -q -9 NAME
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqc
./uqc 1000 & p=$!; sleep 0.2
bb killall -q -9 uqc; wait $p; echo "p=$?"
EOS
## killall -q alone
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall -q; echo "rc=$?"
EOS
## killall -q then NAME
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqc
./uqc 1000 & p=$!; sleep 0.2
bb killall -q uqc; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall -0 only checks
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqc
./uqc 1000 & p=$!; sleep 0.2
bb killall -0 uqc; echo "rc=$?"; bb killall -0 nosuch; echo "rc=$?"; kill $p; wait $p; echo "p=$?"
EOS
## killall without arguments
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall; echo "rc=$?"
EOS
## killall -l
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall -l
EOS
## killall -l with names and numbers
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall -l 9 TERM 143
EOS
## killall bad signal
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall -FOO x; echo "rc=$?"
EOS
## killall -s bad signal
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall -s FOO x; echo "rc=$?"
EOS
## killall -- NAME
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqc
./uqc 1000 & p=$!; sleep 0.2
bb killall -- uqc; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall does not kill itself
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall killall; echo "rc=$?"
EOS
## killall matches the executable name through a symlink name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqlongnamedprocess1234
./uqlongnamedprocess1234 1000 & p=$!; sleep 0.2
bb killall uqlongnamedprocess1234; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall with a name longer than comm
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqlongnamedprocess1234
./uqlongnamedprocess1234 1000 & p=$!; sleep 0.2
bb killall uqlongnamedproc; echo "rc=$?"; kill $p; wait $p; echo "p=$?"
EOS
## killall matches a script by its name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
printf '#!/bin/sh\nsleep 1000 & wait\n' > uqs.sh; chmod +x uqs.sh
./uqs.sh & p=$!; sleep 0.3
bb killall uqs.sh; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall matches a script with a long name through argv1 (comm is truncated)
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
printf '#!/bin/bash\nread x\n' > uqcrazily_long_script_name.sh; chmod +x uqcrazily_long_script_name.sh
sleep 1000 | ./uqcrazily_long_script_name.sh & p=$!; sleep 0.3
bb killall uqcrazily_long_script_name.sh; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall matches argv0 after exec -a
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bash -c 'exec -a uqargv0 sleep 1000' & p=$!; sleep 0.3
bb killall uqargv0; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall matches the path of the executable
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bash -c 'exec -a uqother /bin/sleep 1000' & p=$!; sleep 0.3
bb killall "$(readlink -f /bin/sleep)"; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall matches the basename of the executable
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bash -c 'exec -a uqother2 /bin/sleep 1000' & p=$!; sleep 0.3
bb killall "$(basename "$(readlink -f /bin/sleep)")"; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall a process whose argv0 has a path
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bash -c 'exec -a /opt/xyz/uqpath sleep 1000' & p=$!; sleep 0.3
bb killall uqpath; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall does not match a part of a name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqd
./uqd 1000 & p=$!; sleep 0.2
bb killall uq; echo "rc=$?"; bb killall uqdd; echo "rc=$?"; kill $p; wait $p; echo "p=$?"
EOS
## killall by a name containing a slash that is not an exe
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqd
./uqd 1000 & p=$!; sleep 0.2
bb killall ./uqd; echo "rc=$?"; kill $p; wait $p; echo "p=$?"
EOS
## killall continues after a name without a process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqe
./uqe 1000 & p=$!; ./uqe 1000 & q=$!; sleep 0.2
bb killall nosuch uqe; echo "rc=$?"; wait $p; echo "p=$?"; wait $q; echo "q=$?"
EOS
## killall a stopped process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqf
./uqf 1000 & p=$!; kill -STOP $p; sleep 0.2
bb killall -KILL uqf; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall permission denied for a pid 1 process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall -0 bash; echo "rc=$?"
EOS
## killall empty name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall ''; echo "rc=$?"
EOS
## killall RTMIN+1
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
ln -s "$(command -v sleep)" uqg
./uqg 1000 & p=$!; sleep 0.2
bb killall -RTMIN+1 uqg; wait $p; echo "p=$?"
EOS
## killall --help
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall --help; echo "rc=$?"
EOS
