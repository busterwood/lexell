## stty prints the settings of the terminal [size=100x30]
run bb stty -a
wait
snap
## stty size follows the terminal size [size=61x17]
run bb stty size; bb stty speed; bb stty
wait
snap
## stty -echo hides what is typed
run bb stty -echo; read -r x; bb stty echo; echo "got=$x"
sleep 0.3
type secret
keys Enter
wait
snap
## stty echo shows what is typed again
run bb stty -echo; bb stty echo; read -r y; echo "got=$y"
sleep 0.3
type visible
keys Enter
wait
snap
## stty raw delivers keys at once
run bb stty raw -echo; head -c 3 | od -c; bb stty sane
sleep 0.3
type abc
wait
snap
## stty -icanon returns before the line ends
run bb stty -icanon min 1; head -c 2 | od -c; bb stty icanon
sleep 0.3
type xy
wait
snap
## stty intr changes the interrupt key
run bb stty intr ^X; sleep 30; echo "rc=$?"
sleep 0.3
keys C-x
wait
snap
## stty rows and cols change the size [size=80x24]
run bb stty rows 10 cols 50; bb stty size; bb stty -a | head -1
wait
snap
## stty -g restores the settings
run s=$(bb stty -g); bb stty raw -echo; bb stty $s; test "$s" = "$(bb stty -g)" && echo restored
wait
snap
## stty with a bad argument
run bb stty frob; echo "rc=$?"
wait
snap
