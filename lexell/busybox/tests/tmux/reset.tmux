## reset on a tty writes the escape codes and runs stty sane
$ printf 'hello\n'
run sh -c 'bb reset; echo rc=$?'
wait

## clear on a tty
$ printf 'hello\n'
run bb clear
wait
