## tty on a terminal
run bb tty | sed 's/[0-9][0-9]*$/N/'; bb tty -s; echo "rc=$?"; bb tty a; echo "rc=$?"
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
