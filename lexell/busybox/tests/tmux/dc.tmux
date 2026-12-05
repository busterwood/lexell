## dc interactive evaluates
run bb dc; echo "rc=$?"
sleep 0.4
snap
type 1 2+p
keys Enter
sleep 0.2
snap
type q
keys Enter
wait
snap
## dc interactive continues after an error
run bb dc; echo "rc=$?"
sleep 0.4
type +
keys Enter
sleep 0.2
type 5p
keys Enter
sleep 0.2
snap
keys C-d
wait
## dc interactive keeps the stack
run bb dc; echo "rc=$?"
sleep 0.4
type 1 2 3
keys Enter
type f
keys Enter
sleep 0.2
type +f
keys Enter
sleep 0.2
snap
keys C-d
wait
## dc interactive history and editing
run bb dc; echo "rc=$?"
sleep 0.4
type 6 7*p
keys Enter
sleep 0.2
keys Up
keys Left Left BSpace
type 8
keys Enter
sleep 0.2
snap
keys C-d
wait
## dc interactive question mark
run bb dc; echo "rc=$?"
sleep 0.4
type ?p
keys Enter
sleep 0.2
type 99
keys Enter
sleep 0.2
snap
keys C-d
wait
## dc interactive with script argument
$ printf '5sa\n' > s.dc
run bb dc s.dc; echo "rc=$?"
sleep 0.4
snap
## dc interactive with -x
run bb dc -x; echo "rc=$?"
sleep 0.4
type 5 sfoo lfoo p
keys Enter
sleep 0.2
snap
keys C-d
wait
## dc interactive macro error
run bb dc; echo "rc=$?"
sleep 0.4
type [1 +]x
keys Enter
sleep 0.2
type 3p
keys Enter
sleep 0.2
snap
keys C-d
wait
## dc interactive bad macro text
run bb dc; echo "rc=$?"
sleep 0.4
type [@]x
keys Enter
sleep 0.2
type 3p
keys Enter
sleep 0.2
snap
keys C-d
wait
## dc interactive e option does not prompt
run bb dc -e '5p'; echo "rc=$?"
wait
snap
## dc interactive history up and down
run bb dc; echo "rc=$?"
sleep 0.4
type 1p
keys Enter
type 2p
keys Enter
sleep 0.2
keys Up Up
sleep 0.2
snap
keys Down
sleep 0.2
snap
keys Enter
sleep 0.2
snap
keys C-d
wait
## dc ctrl-c interrupts a calculation and returns to the prompt
run bb dc; echo "rc=$?"
sleep 0.4
type [lax]salax
keys Enter
sleep 0.5
keys C-c
sleep 0.3
type 6 7*p
keys Enter
sleep 0.2
snap
keys C-d
wait
snap
