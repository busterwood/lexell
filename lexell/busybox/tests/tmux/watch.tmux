## watch clears the screen and shows the header [size=80x10,skip=the header holds the wall clock time of each run; difftest covers it with the time masked]
$ printf 'one\ntwo\n' > f
run bb watch -n 100 cat f
sleep 0.5
snap
keys C-c
wait
## watch header in a terminal too narrow for the time [size=20x8]
run bb watch -n 100 echo a long command
sleep 0.5
snap
keys C-c
wait
## watch -t on a terminal [size=40x6]
run bb watch -t -n 100 echo no header
sleep 0.5
snap
keys C-c
wait
## watch shows the new output after a period [size=60x6]
$ printf 'v1\n' > f
run bb watch -n 1 -t cat f
sleep 0.4
snap
$ printf 'v2\n' > f
sleep 1.2
snap
keys C-c
wait
## watch output taller than the screen [size=40x6]
run bb watch -n 100 -t seq 1 20
sleep 0.5
snap
keys C-c
wait
