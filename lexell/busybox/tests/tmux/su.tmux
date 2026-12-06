## su -c as root runs the command under the target user
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/su -c 'echo uid=$(/bin/id -u) home=$HOME shell=$SHELL' alice
sleep 0.5
snap
wait

## su -l clears the environment and changes to the home directory
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so FOO=bar /bin/su - alice -c 'echo foo=[$FOO] home=$HOME shell=$SHELL'
sleep 0.5
snap
wait

## su -m keeps the environment and HOME
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so HOME=/tmp FOO=bar /bin/su -m alice -c 'echo foo=[$FOO] home=$HOME'
sleep 0.5
snap
wait

## su -s chooses the shell and passes the command operands
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/su -s /bin/sh -c 'echo $0:$1' alice one two
sleep 0.5
snap
wait

## su to a uid with no mapping dies at setuid, as the reference does
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/su -c 'echo hi' bob
sleep 0.5
snap
wait

## su refuses an unknown user
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/su -c 'echo hi' nosuch
sleep 0.5
snap
wait

## su reports a shell it cannot execute
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/su -s /nonexistent -c 'echo hi' alice
sleep 0.5
snap
wait

## su without a command starts the target shell
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/su alice
sleep 0.8
snap
type echo shell-ran
keys Enter
sleep 0.3
snap
type exit
keys Enter
wait
