## renice -n relative
sleep 1 & p=$!; bb renice -n 5 $p; bb renice -n 0 -p $p | head -0; ps -o ni= -p $p; wait
## renice absolute
sleep 1 & p=$!; bb renice 7 $p; ps -o ni= -p $p; wait
## renice -p keyword
sleep 1 & p=$!; bb renice 4 -p $p; ps -o ni= -p $p; wait
## renice -n5 attached
sleep 1 & p=$!; bb renice -n5 $p; ps -o ni= -p $p; wait
## renice relative twice
sleep 1 & p=$!; bb renice -n 2 $p; bb renice -n 3 $p; ps -o ni= -p $p; wait
## renice -p attached pid
sleep 1 & p=$!; bb renice 6 -p$p; ps -o ni= -p $p; wait
## renice multiple pids
sleep 1 & p=$!; sleep 1 & q=$!; bb renice 3 $p $q; ps -o ni= -p $p; ps -o ni= -p $q; wait
## renice -g group
set -m 2>/dev/null; sleep 1 & p=$!; bb renice 5 -g $(ps -o pgid= -p $p | tr -d ' '); ps -o ni= -p $p; wait
## renice -u user
bb renice 0 -u $(id -un); echo "rc=$?"
## renice -u unknown user
bb renice 0 -u nosuchuser_xyz; echo "rc=$?"
## renice lowering without privileges fails
sleep 1 & p=$!; bb renice 5 $p; bb renice 2 $p; echo "rc=$?"; wait
## renice negative increases priority needs root
sleep 1 & p=$!; bb renice -n -3 $p; echo "rc=$?"; wait
## renice no process
bb renice 5 99999999; echo "rc=$?"
## renice invalid pid
bb renice 5 abc; echo "rc=$?"
## renice negative pid text
bb renice 5 -5; echo "rc=$?"
## renice one bad one good
sleep 1 & p=$!; bb renice 4 abc $p; echo "rc=$?"; ps -o ni= -p $p; wait
## renice no arguments
bb renice; echo "rc=$?"
## renice only priority
bb renice 5; echo "rc=$?"
## renice only -n
bb renice -n; echo "rc=$?"
## renice bad priority
bb renice abc 1; echo "rc=$?"
## renice priority out of range
bb renice 1073741824 1; echo "rc=$?"
## renice big pid
bb renice 5 4294967296; echo "rc=$?"
## renice pid just under limit
bb renice 5 4294967295; echo "rc=$?"
## renice root-owned init fails
bb renice 5 1; echo "rc=$?"
## renice raises priority [root]
sleep 1 & p=$!; bb renice -n -4 $p; echo "rc=$?"; ps -o ni= -p $p; wait
