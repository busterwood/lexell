## flock runs a command with a lock
bb flock f echo locked; echo "rc=$?"; test -f f && echo created
## flock exit status of command
bb flock f sh -c 'exit 7'; echo "rc=$?"
## flock -s shared
bb flock -s f echo shared; echo "rc=$?"
## flock -x exclusive
bb flock -x f echo excl; echo "rc=$?"
## flock -u unlock
bb flock -u f echo unlock; echo "rc=$?"
## flock -n free lock
bb flock -n f echo nb; echo "rc=$?"
## flock -n held lock fails
touch f; (bb flock f sleep 1) & sleep 0.3; bb flock -n f echo no; echo "rc=$?"; wait
## flock -n shared on shared lock
touch f; (bb flock -s f sleep 1) & sleep 0.3; bb flock -sn f echo shared-ok; echo "rc=$?"; wait
## flock -s on exclusive held fails with -n
touch f; (bb flock -x f sleep 1) & sleep 0.3; bb flock -sn f echo no; echo "rc=$?"; wait
## flock --nonblock long option
touch f; (bb flock f sleep 1) & sleep 0.3; bb flock --nonblock f echo no; echo "rc=$?"; wait
## flock --shared --exclusive --unlock long options
bb flock --shared f echo a; bb flock --exclusive f echo b; bb flock --unlock f echo c
## flock waits for lock
touch f; (bb flock f sleep 0.5) & sleep 0.2; bb flock f echo got; echo "rc=$?"; wait
## flock -c command string
bb flock f -c 'echo one; echo two'; echo "rc=$?"
## flock --command
bb flock f --command 'echo cmd'; echo "rc=$?"
## flock -c with two arguments
bb flock f -c echo a; echo "rc=$?"
## flock with fd number
exec 9>lk; bb flock 9; echo "rc=$?"
## flock fd number with command
exec 9>lk; bb flock 9 echo; echo "rc=$?"
## flock bad fd
bb flock 99; echo "rc=$?"
## flock directory as file
mkdir d; bb flock d echo dir; echo "rc=$?"
## flock cannot create
bb flock /nonexistent/x echo a; echo "rc=$?"
## flock command not found
bb flock f /nonexistent/prog; echo "rc=$?"
## flock command options are passed through
bb flock f echo -n hi; echo
## flock no arguments
bb flock; echo "rc=$?"
## flock bad option
bb flock -z f echo; echo "rc=$?"
## flock lock only (no command)
bb flock f; echo "rc=$?"
## flock invalid fd text
bb flock x; echo "rc=$?"
