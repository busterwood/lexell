## tty on a terminal
run { bb tty; bb tty -s; echo "rc=$?"; bb tty a; echo "rc=$?"; } 2>&1 | sed 's#/dev/pts/[0-9]*#/dev/pts/N#'
wait
snap
## tty with a redirected stdin on a terminal
run bb tty < /dev/null; echo "rc=$?"; echo | bb tty; echo "rc=$?"
wait
snap
## tty -s on a terminal status
run bb tty -s; echo "rc=$?"; bb tty -s < /dev/null; echo "rc=$?"
wait
snap
