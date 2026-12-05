## head reads lines typed on the terminal and stops after N
run bb head -n 2
type one
keys Enter
type two
keys Enter
sleep 0.3
snap
type three
keys Enter
wait
snap
## head -c on terminal input
run bb head -c 4
type abcdef
keys Enter
wait
snap
## head all but the last line on terminal input
run bb head -n -1
type first
keys Enter
type second
keys Enter
sleep 0.3
snap
keys C-d
wait
snap
