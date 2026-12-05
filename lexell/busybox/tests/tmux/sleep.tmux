## sleep interrupted by C-c
run bb sleep 30; echo "rc=$?"
sleep 0.5
keys C-c
wait
snap
## sleep runs until it finishes
run bb sleep 0.5; echo "rc=$?"
wait
snap
## sleep inf interrupted by C-c
run bb sleep inf; echo "rc=$?"
sleep 0.5
keys C-c
wait
snap
## sleep with a bad argument shows usage
run bb sleep 1x; echo "rc=$?"
wait
snap
