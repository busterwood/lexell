## kill -l lists the signals
bb kill -l
## kill -l NUMBER prints names
bb kill -l 1 2 9 15 17 0 128 130 137 143 255 256 1000
## kill -l NAME prints numbers
bb kill -l HUP int SIGTERM sigkill USR1 chld io iot RTMIN RTMAX RTMIN+3 RTMAX-2 STKFLT SYS 0 1 64 65
## kill -l bad name
bb kill -l FOO; echo "rc=$?"
## kill -l stops at the first bad name
bb kill -l INT FOO TERM; echo "rc=$?"
## kill -l bad number
bb kill -l 99999999999; echo "rc=$?"
## kill -l RTMIN+99
bb kill -l RTMIN+99; echo "rc=$?"
## kill -l negative number
bb kill -l -1; echo "rc=$?"
## kill -l empty argument
bb kill -l ''; echo "rc=$?"
## kill -l 12abc
bb kill -l 12abc; echo "rc=$?"
## kill without arguments
bb kill; echo "rc=$?"
## kill with only a signal
bb kill -9; echo "rc=$?"
## kill TERMs a process by default
sleep 1000 & p=$!; bb kill $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -9
sleep 1000 & p=$!; bb kill -9 $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -KILL
sleep 1000 & p=$!; bb kill -KILL $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -SIGKILL
sleep 1000 & p=$!; bb kill -SIGKILL $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -kill lower case
sleep 1000 & p=$!; bb kill -kill $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -HUP
sleep 1000 & p=$!; bb kill -HUP $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -s TERM
sleep 1000 & p=$!; bb kill -s TERM $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -s 9
sleep 1000 & p=$!; bb kill -s 9 $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -sKILL attached
sleep 1000 & p=$!; bb kill -sKILL $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -segv is -SEGV, not -sSIG
sleep 1000 & p=$!; bb kill -segv $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -sSEGV
sleep 1000 & p=$!; bb kill -sSEGV $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -s without a signal
sleep 1000 & p=$!; bb kill -s; echo "rc=$?"; kill $p 2>/dev/null; wait $p 2>/dev/null
## kill -s alone then a pid
sleep 1000 & p=$!; bb kill -s $p 2>&1 | sed -E 's/[0-9]{5,}/PID/g'; echo "rc=${PIPESTATUS[0]}"; kill $p 2>/dev/null; wait $p 2>/dev/null
## kill -s bad signal
sleep 1000 & p=$!; bb kill -s FOO $p; echo "rc=$?"; kill $p 2>/dev/null; wait $p 2>/dev/null
## kill -sFOO
sleep 1000 & p=$!; bb kill -sFOO $p; echo "rc=$?"; kill $p 2>/dev/null; wait $p 2>/dev/null
## kill bad signal name
sleep 1000 & p=$!; bb kill -FOO $p 2>&1 | sed -E 's/[0-9]{5,}/PID/g'; echo "rc=${PIPESTATUS[0]}"; kill $p 2>/dev/null; wait $p 2>/dev/null
## kill -0 tests for a process
sleep 1000 & p=$!; bb kill -0 $p; echo "rc=$?"; bb kill -0 99999999; echo "rc=$?"; kill $p 2>/dev/null; wait $p 2>/dev/null
## kill -0 on a gone process
sleep 1000 & p=$!; kill $p 2>/dev/null; wait $p 2>/dev/null; bb kill -0 $p 2>&1 | sed -E 's/[0-9]{5,}/PID/g'; echo "rc=${PIPESTATUS[0]}"
## kill several pids
sleep 1000 & p=$!; sleep 1000 & q=$!; bb kill $p $q; wait $p 2>/dev/null; echo "wait=$?"; wait $q 2>/dev/null; echo "wait=$?"
## kill continues after a failure
sleep 1000 & p=$!; bb kill 99999999 $p; echo "rc=$?"; wait $p 2>/dev/null; echo "wait=$?"
## kill continues after an invalid number
sleep 1000 & p=$!; bb kill x $p; echo "rc=$?"; wait $p 2>/dev/null; echo "wait=$?"
## kill invalid number
bb kill abc; echo "rc=$?"
## kill number with trailing junk
bb kill 12abc; echo "rc=$?"
## kill number with a sign
sleep 1000 & p=$!; bb kill +$p 2>&1 | sed -E 's/[0-9]{5,}/PID/g'; echo "rc=${PIPESTATUS[0]}"; kill $p 2>/dev/null; wait $p 2>/dev/null
## kill negative number out of range
bb kill 99999999999; echo "rc=$?"
## kill empty argument
bb kill ''; echo "rc=$?"
## kill -- ends the options
sleep 1000 & p=$!; bb kill -- $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -9 -- pid
sleep 1000 & p=$!; bb kill -9 -- $p 2>&1 | sed -E 's/[0-9]{5,}/PID/g'; echo "rc=${PIPESTATUS[0]}"; kill $p 2>/dev/null; wait $p 2>/dev/null
## kill - alone
bb kill -; echo "rc=$?"
## kill no such process
bb kill 99999999; echo "rc=$?"
## kill pid 1 permission or no permission
bb kill -0 1; echo "rc=$?"
## kill a process group with a negative pid
set -m; sleep 1000 & p=$!; bb kill -- -$p; wait $p 2>/dev/null; echo "wait=$?"
## kill the stopped and continued process
sleep 1000 & p=$!; bb kill -STOP $p; sleep 0.2; grep -c ' T ' /proc/$p/stat; bb kill -CONT $p; sleep 0.2; grep -c ' S ' /proc/$p/stat; kill -9 $p; wait $p 2>/dev/null
## kill --help
bb kill --help; echo "rc=$?"
## kill -USR1 to a trapping shell
sh -c 'trap "echo got usr1" USR1; echo ready; while :; do sleep 0.05; done' > out & p=$!; sleep 0.5; bb kill -USR1 $p; sleep 0.3; kill -9 $p; wait $p 2>/dev/null; cat out
## kill with a real-time signal
sh -c 'trap "echo got rt" RTMIN+1 2>/dev/null; echo ready; while :; do sleep 0.05; done' > out 2>&1 & p=$!; sleep 0.5; bb kill -RTMIN+1 $p; sleep 0.3; kill -9 $p; wait $p 2>/dev/null; cat out
## kill a pid with leading spaces
sleep 1000 & p=$!; bb kill " $p" 2>&1 | sed -E 's/[0-9]{5,}/PID/g'; echo "rc=${PIPESTATUS[0]}"; kill $p 2>/dev/null; wait $p 2>/dev/null
## kill lowercase sig prefix
sleep 1000 & p=$!; bb kill -sigterm $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -s with lowercase
sleep 1000 & p=$!; bb kill -s kill $p; wait $p 2>/dev/null; echo "wait=$?"
## kill -s SIGTERM
sleep 1000 & p=$!; bb kill -s SIGTERM $p; wait $p 2>/dev/null; echo "wait=$?"
## kill signal number 0 named EXIT
bb kill -EXIT $$; echo "rc=$?"
## kill -l with a signal list after non-digit
bb kill -l TERM 15 KILL 9
