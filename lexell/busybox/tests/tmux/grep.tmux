## grep filters lines typed on the terminal
run bb grep a
type apple
keys Enter
type berry
keys Enter
type banana
keys Enter
snap
keys C-d
wait
## grep --color on a terminal is accepted and prints plain text
$ printf 'one apple\ntwo pear\n' > f
run bb grep --color=auto -n a f
sleep 0.3
snap
wait
## grep -c and context on a terminal
$ printf 'a\nm\nb\nc\nm\nd\n' > f
run bb grep -n -C1 m f
sleep 0.3
snap
wait
