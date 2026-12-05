## script records an interactive session
run SHELL=/bin/sh PS1='$ ' bb script f; echo "rc=$?"
sleep 0.5
type echo hello
keys Enter
sleep 0.3
type exit
keys Enter
wait
snap
$ cat -v f | head -c 300
## script quiet with a command on a terminal
run bb script -q -c 'echo on a tty; tty | sed s,[0-9]*$,N,' f; od -c f | head -4
wait
snap
## script passes terminal size to the child [size=100x30]
run bb script -q -c 'stty size' f; cat -v f
wait
snap
## script restores the terminal modes
run bb script -q -c 'stty -a | head -1 >/dev/null' f; stty -a | grep -c '\-echo'
wait
snap
## script ctrl-c goes to the child
run SHELL=/bin/sh PS1='$ ' bb script -q f; echo "rc=$?"
sleep 0.5
type sleep 30
keys Enter
sleep 0.3
keys C-c
sleep 0.3
type exit
keys Enter
wait
snap
## script exit status and done message
run SHELL=/bin/sh PS1='$ ' bb script f; echo "rc=$?"
sleep 0.5
type exit 3
keys Enter
wait
snap
## script appends to an existing file
run echo before > f; SHELL=/bin/sh PS1='$ ' bb script -q -a f; cat -v f | head -c 200
sleep 0.5
type echo more
keys Enter
sleep 0.3
type exit
keys Enter
wait
snap
