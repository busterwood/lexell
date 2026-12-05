## ps cuts the lines to the terminal width
run export -f bb; unshare -rpf --mount-proc bash -c 'bash -c "exec -a uqlong_0123456789_0123456789_0123456789_0123456789_0123456789_0123456789_0123456789_0123456789 sleep 1000" & sleep 0.3; bb ps -o pid,user,args; bb ps -o pid=PROCESSIDENTIFIER_THATISVERYLONG_AND_MORE,user,comm,args'
wait
snap
## ps in a narrow terminal [size=30x10]
run export -f bb; unshare -rpf --mount-proc bash -c 'bash -c "exec -a uqlong_0123456789_0123456789 sleep 1000" & sleep 0.3; bb ps -o pid,user,time,args; bb ps -o pid,user,time,comm'
wait
snap
## ps -o with a column wider than the terminal [size=20x8]
run export -f bb; unshare -rpf --mount-proc bash -c 'bb ps -o user,group,comm,pid | grep -v " ps"; bb ps -o user,group,comm,pid'
wait
snap
## ps on a terminal shows the same as in a pipe
run export -f bb; unshare -rpf --mount-proc bash -c 'bb ps -o pid,comm=NAME'
wait
snap
