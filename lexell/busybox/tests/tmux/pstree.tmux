## pstree uses the width of the terminal
run export -f bb; unshare -rpf --mount-proc bash -c 'mkfifo q; for i in 1 2 3; do sleep 1000 & done; (sleep 1000 & wait) & read -t 0.3 <> q; bb pstree; bb pstree -p'
wait
snap
## pstree in a narrow terminal [size=24x12]
run export -f bb; unshare -rpf --mount-proc bash -c 'mkfifo q; sleep 1000 & (sleep 1000 & wait) & read -t 0.3 <> q; bb pstree; bb pstree -p'
wait
snap
## pstree in a wide terminal [size=140x10]
run export -f bb; unshare -rpf --mount-proc bash -c 'mkfifo q; sleep 1000 & (sleep 1000 & wait) & read -t 0.3 <> q; bb pstree -p'
wait
snap
