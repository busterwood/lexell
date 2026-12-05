## nice runs an interactive program
run bb nice cat; echo "rc=$?"
type hello
keys Enter
keys C-d
wait
snap
## nice program interrupted by C-c
run bb nice sleep 30; echo "rc=$?"
sleep 0.4
keys C-c
wait
snap
## nice prints the niceness on a terminal
run bb nice; bb nice -n 3 sh -c 'bb nice' 2>/dev/null | head -1; echo "rc=$?"
wait
snap
