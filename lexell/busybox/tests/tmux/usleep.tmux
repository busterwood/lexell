## usleep interrupted by C-c
run bb usleep 30000000; echo "rc=$?"
sleep 0.5
keys C-c
wait
snap
## usleep finishes
run bb usleep 300000; echo "rc=$?"
wait
snap
