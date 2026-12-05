## pstree uses the width of the terminal
run export -f bb; unshare -rpf --mount-proc bash -c 'for i in 1 2 3; do sleep 1000 & done; (sleep 1000 & wait) & sleep 0.3; bb pstree; bb pstree -p'
wait
snap
## pstree in a narrow terminal [size=24x12]
run export -f bb; unshare -rpf --mount-proc bash -c 'sleep 1000 & (sleep 1000 & wait) & sleep 0.3; bb pstree; bb pstree -p'
wait
snap
## pstree in a wide terminal [size=140x10]
run export -f bb; unshare -rpf --mount-proc bash -c 'sleep 1000 & (sleep 1000 & wait) & sleep 0.3; bb pstree -p'
wait
snap
