## mesg reports and toggles
run bb mesg; bb mesg n; bb mesg; bb mesg y; bb mesg; echo "rc=$?"
wait
snap
## mesg on a tty with bad argument
run bb mesg x; echo "rc=$?"; bb mesg y n; echo "rc=$?"
wait
snap
## mesg stdin not a tty
run bb mesg < /dev/null; echo "rc=$?"; bb mesg y < /dev/null; echo "rc=$?"
wait
snap
## mesg changes the tty mode
run bb mesg n; stat -c %A $(tty | sed 's/^/\//;s/^\/\///'); bb mesg y; stat -c %A /proc/self/fd/0 | cut -c1-6
wait
snap
