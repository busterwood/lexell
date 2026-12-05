## killall5 -l
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall5 -l
EOS
## killall5 -l with names
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall5 -l 9 KILL 143
EOS
## killall5 -l bad name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall5 -l FOO; echo "rc=$?"
EOS
## killall5 signals processes in other sessions
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; setsid sleep 1000 & q=$!; sleep 0.3
bb killall5; echo "rc=$?"; wait $p; echo "p=$?"; wait $q; echo "q=$?"
EOS
## killall5 leaves its own session alone
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
sleep 1000 & p=$!; setsid sleep 1000 & q=$!; sleep 0.3
bb killall5 -9; echo "rc=$?"; wait $q; echo "q=$?"; kill -0 $p && echo alive; kill $p; wait $p; echo "p=$?"
EOS
## killall5 with nobody to signal returns 2
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
sleep 1000 & p=$!; sleep 0.2
bb killall5; echo "rc=$?"; kill $p; wait $p; echo "p=$?"
EOS
## killall5 -KILL
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 0.3
bb killall5 -KILL; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall5 -s HUP
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 0.3
bb killall5 -s HUP; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall5 -sHUP attached
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 0.3
bb killall5 -sHUP; echo "rc=$?"; wait $p; echo "p=$?"
EOS
## killall5 -o PID omits a process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; setsid sleep 1000 & q=$!; sleep 0.3
bb killall5 -o $p; echo "rc=$?"; wait $q; echo "q=$?"; kill -0 $p && echo alive; kill -9 $p; wait $p; echo "p=$?"
EOS
## killall5 -oPID attached
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; setsid sleep 1000 & q=$!; sleep 0.3
bb killall5 -o$p; echo "rc=$?"; wait $q; echo "q=$?"; kill -0 $p && echo alive; kill -9 $p; wait $p; echo "p=$?"
EOS
## killall5 -9 -o PID -o PID
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; setsid sleep 1000 & q=$!; setsid sleep 1000 & r=$!; sleep 0.3
bb killall5 -9 -o $p -o $q; echo "rc=$?"; wait $r; echo "r=$?"; kill -0 $p && echo alive; kill -0 $q && echo alive; kill -9 $p $q; wait $p; wait $q
EOS
## killall5 -o omitting everything returns 2
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 0.3
bb killall5 -o $p; echo "rc=$?"; kill -9 $p; wait $p
EOS
## killall5 bad option after the signal
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 0.3
bb killall5 -9 -x; echo "rc=$?"; kill -0 $p && echo alive; kill -9 $p; wait $p
EOS
## killall5 -o with a bad number
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 0.3
bb killall5 -o abc; echo "rc=$?"; kill -0 $p && echo alive; kill -9 $p; wait $p
EOS
## killall5 -o without a number
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 0.3
bb killall5 -o; echo "rc=$?"; kill -0 $p && echo alive; kill -9 $p; wait $p
EOS
## killall5 operand that is not an option
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 0.3
bb killall5 foo; echo "rc=$?"; kill -0 $p && echo alive; kill -9 $p; wait $p
EOS
## killall5 bad signal name
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall5 -FOO; echo "rc=$?"
EOS
## killall5 -STOP does not continue
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 0.3
bb killall5 -STOP; echo "rc=$?"; sleep 0.2; awk '{print $3}' /proc/$p/stat; kill -CONT $p; kill -9 $p; wait $p; echo "p=$?"
EOS
## killall5 -CONT
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 0.3; kill -STOP $p; sleep 0.2
bb killall5 -CONT; echo "rc=$?"; sleep 0.2; awk '{print $3}' /proc/$p/stat; kill -9 $p; wait $p; echo "p=$?"
EOS
## killall5 stops and continues a process it does not signal
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 0.3
bb killall5 -o $p -USR1; echo "rc=$?"; sleep 0.2; awk '{print $3}' /proc/$p/stat; kill -9 $p; wait $p; echo "p=$?"
EOS
## killall5 -0
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
setsid sleep 1000 & p=$!; sleep 0.3
bb killall5 -0; echo "rc=$?"; kill -0 $p && echo alive; kill -9 $p; wait $p
EOS
## killall5 --help
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb killall5 --help; echo "rc=$?"
EOS
