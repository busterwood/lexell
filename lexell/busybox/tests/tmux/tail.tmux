## tail -f follows a growing file until C-c
$ seq 1 3 > f
run (sleep 0.7; echo four >> f; sleep 1.1; echo five >> f) & bb tail -n 2 -f f
sleep 0.4
snap
sleep 1.0
snap
sleep 1.5
snap
keys C-c
wait
snap
## tail -f two files prints headers on switch
$ seq 1 2 > a; seq 3 4 > b
run (sleep 0.7; echo x >> a; sleep 1.1; echo y >> b) & bb tail -n 1 -f a b
sleep 0.4
snap
sleep 1.0
snap
sleep 1.3
snap
keys C-c
wait
## tail reading typed lines from the terminal
run bb tail -n 2
type one
keys Enter
type two
keys Enter
type three
keys Enter
keys C-d
wait
snap
## tail -c from the terminal
run bb tail -c 5
type abcdefgh
keys Enter
keys C-d
wait
snap
