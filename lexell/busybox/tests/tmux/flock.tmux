## flock -n fails while the lock is held
run bb flock f sleep 2 & sleep 0.3; bb flock -n f echo got; echo "rc=$?"; wait
sleep 2.5
snap
## flock waits for a held lock
run bb flock f sleep 1 & sleep 0.3; bb flock f echo got-it; echo "rc=$?"; wait
sleep 2
snap
## flock -c on a terminal
run bb flock f -c 'echo in-shell; exit 3'; echo "rc=$?"
wait
snap
## flock interrupted while waiting
run bb flock f sleep 3 & sleep 0.3; bb flock f echo no
sleep 0.8
keys C-c
sleep 0.4
snap
