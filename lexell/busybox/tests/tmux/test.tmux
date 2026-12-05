## test -t on a terminal
run bb test -t 0; echo "stdin tty rc=$?"; bb test -t 1; echo "stdout tty rc=$?"; bb test -t 2; echo "stderr tty rc=$?"; bb test -t 3; echo "fd3 rc=$?"
wait
snap
## test -t with redirections
run bb test -t 0 < /dev/null; echo "rc=$?"; bb test -t 1 | cat; echo "rc=$?"; bb '[' -t 0 ']'; echo "rc=$?"; bb '[[' -t 1 ']]'; echo "rc=$?"
wait
snap
## test -t with a descriptor named by a variable and an error message
run bb test -t x; echo "rc=$?"; bb test -t 0 -a -t 1; echo "rc=$?"; bb test ! -t 0; echo "rc=$?"
wait
snap
