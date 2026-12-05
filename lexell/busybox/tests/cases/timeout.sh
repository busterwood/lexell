## timeout kills a slow program
sh -c "$BB_LINKS/timeout 0.3 $BB_LINKS/sleep 5; echo rc=\$?"
## timeout lets a fast program finish
sh -c "$BB_LINKS/timeout 5 $BB_LINKS/sleep 0.1; echo rc=\$?"
## timeout passes the exit status
sh -c "$BB_LINKS/timeout 5 sh -c 'exit 7'; echo rc=\$?"
## timeout passes arguments
bb timeout 5 sh -c 'echo "$1 $2"' sh a b
## timeout -s KILL
sh -c "$BB_LINKS/timeout -s KILL 0.3 $BB_LINKS/sleep 5; echo rc=\$?"
## timeout -s with number
sh -c "$BB_LINKS/timeout -s 9 0.3 $BB_LINKS/sleep 5; echo rc=\$?"
## timeout -s with SIG prefix
sh -c "$BB_LINKS/timeout -s SIGKILL 0.3 $BB_LINKS/sleep 5; echo rc=\$?"
## timeout -s HUP
sh -c "$BB_LINKS/timeout -s HUP 0.3 $BB_LINKS/sleep 5; echo rc=\$?"
## timeout -s USR1
sh -c "$BB_LINKS/timeout -s usr1 0.3 $BB_LINKS/sleep 5; echo rc=\$?"
## timeout -s INT
sh -c "trap '' INT; $BB_LINKS/timeout -s INT 0.3 $BB_LINKS/sleep 5; echo rc=\$?" | head -2
## timeout -s unknown signal
bb timeout -s FOO 1 true; echo "rc=$?"
## timeout -s 0 sends nothing
bb timeout -s 0 0.2 sleep 0.5; echo "rc=$?"
## timeout -s 99
bb timeout -s 99 1 true; echo "rc=$?"
## timeout -s RTMIN+1
sh -c "$BB_LINKS/timeout -s RTMIN+1 0.3 $BB_LINKS/sleep 5; echo rc=\$?"
## timeout -s IO
sh -c "$BB_LINKS/timeout -s IO 0.3 $BB_LINKS/sleep 5; echo rc=\$?"
## timeout -k escalates to KILL
sh -c "$BB_LINKS/timeout -k 0.3 0.2 sh -c 'trap \"\" TERM; sleep 5'; echo rc=\$?"
## timeout -k not needed
sh -c "$BB_LINKS/timeout -k 5 0.2 $BB_LINKS/sleep 5; echo rc=\$?"
## timeout term ignored without -k runs to the end
sh -c "$BB_LINKS/timeout 0.2 sh -c 'trap \"\" TERM; sleep 0.6; echo done'; echo rc=\$?"
## timeout fractional seconds
sh -c "$BB_LINKS/timeout 0.25 $BB_LINKS/sleep 5; echo rc=\$?"
## timeout with a suffix
sh -c "$BB_LINKS/timeout 0.005m $BB_LINKS/sleep 5; echo rc=\$?"
## timeout minutes suffix lets the command finish
bb timeout 1m true; echo "rc=$?"
## timeout zero
sh -c "$BB_LINKS/timeout 0 $BB_LINKS/sleep 0.3; echo rc=\$?"
## timeout bad duration
bb timeout x true; echo "rc=$?"
## timeout bad duration fraction
bb timeout 1.x true; echo "rc=$?"
## timeout negative duration
bb timeout -1 true; echo "rc=$?"
## timeout bad kill duration
bb timeout -k x 1 true; echo "rc=$?"
## timeout missing program
bb timeout 1; echo "rc=$?"
## timeout missing duration
bb timeout; echo "rc=$?"
## timeout -s without program
bb timeout -s TERM; echo "rc=$?"
## timeout program not found
bb timeout 1 /nonexistent/prog; echo "rc=$?"
## timeout program name not found
bb timeout 1 nonexistent-prog-xyz; echo "rc=$?"
## timeout not executable
: > f; chmod 644 f; bb timeout 1 ./f; echo "rc=$?"
## timeout bad option
bb timeout -x 1 true; echo "rc=$?"
## timeout --help
bb timeout --help; echo "rc=$?"
## timeout option after the duration is the program's
bb timeout 5 sh -c 'echo "$1"' sh -s
## timeout stops option parsing at the duration
bb timeout 5 echo -s TERM
## timeout keeps stdin for the command
echo hello | bb timeout 5 cat
## timeout keeps stdout for the command
bb timeout 5 echo out > f; cat f
## timeout keeps the environment
A=1 bb timeout 5 sh -c 'echo "$A"'
## timeout the program is the original process
bb timeout 5 sh -c 'echo $PPID' | grep -Eq '^[0-9]+$' && echo ok
## timeout does not leave the watcher behind
bb timeout 5 true; sleep 0.2; echo done
## timeout watcher exits when the command ends early
sh -c "$BB_LINKS/timeout 30 $BB_LINKS/sleep 0.1; echo rc=\$?"
## timeout a command killed by another signal
sh -c "$BB_LINKS/timeout 5 sh -c 'kill -9 \$\$'; echo rc=\$?"
## timeout command that traps TERM and exits
bb timeout 0.3 sh -c 'trap "echo got-term; exit 3" TERM; while :; do sleep 0.05; done'; echo "rc=$?"
## timeout duration with d and h suffix
bb timeout 1d true; bb timeout 1h true; bb timeout 0.0001s true; echo "rc=$?"
## timeout duration larger than the range
bb timeout 99999999999999999999999 true; echo "rc=$?"
## timeout two second duration finishing early
bb timeout 2 sh -c 'sleep 0.2; echo finished'
## timeout -- before the duration
bb timeout -- 5 true; echo "rc=$?"
