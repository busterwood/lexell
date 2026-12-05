## timeout kills an interactive child
run bb timeout 1 cat; echo "rc=$?"
type hello
keys Enter
sleep 0.4
snap
sleep 1
wait
snap
## timeout kills an interactive shell
run bb timeout 1 sh; echo "rc=$?"
type echo hi
keys Enter
sleep 0.4
snap
sleep 1
wait
snap
## timeout with C-c on the child
run bb timeout 5 sleep 30; echo "rc=$?"
sleep 0.4
keys C-c
wait
snap
## timeout lets an interactive child finish
run bb timeout 5 cat; echo "rc=$?"
type done
keys Enter
keys C-d
wait
snap
## timeout -s INT delivers a terminal style interrupt
run bb timeout -s INT 0.5 sleep 30; echo "rc=$?"
wait
snap
## timeout -k kills a child that ignores TERM
run ( bb timeout -k 0.5 0.5 sh -c 'trap "" TERM; sleep 30'; echo "rc=$?" ) 2>/dev/null
wait
snap
