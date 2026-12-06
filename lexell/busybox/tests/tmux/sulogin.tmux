## sulogin takes the root password and starts a shell
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/sulogin
sleep 0.5
snap
type secret
keys Enter
sleep 0.8
snap
type echo shell-ran
keys Enter
sleep 0.3
snap
type exit
keys Enter
wait

## sulogin -p starts a login shell
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/sulogin -p
sleep 0.5
type secret
keys Enter
sleep 0.8
type echo shell=$0
keys Enter
sleep 0.3
snap
type exit
keys Enter
wait

## sulogin reports a wrong password and asks again; ^D leaves with 0
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/sulogin
sleep 0.5
type wrong
keys Enter
sleep 3.5
snap
keys C-d
wait

## sulogin -t 1 times out at the prompt
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/sulogin -t 1
sleep 2
snap
wait

## sulogin with an empty root password runs the shell without asking
$ bash "$BB_TMUX_DIR/login_prep.sh" nopw
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/sulogin
sleep 0.8
snap
type exit
keys Enter
wait

## sulogin honors SUSHELL
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env SUSHELL=/bin/prel /bin/sulogin
sleep 0.5
type secret
keys Enter
sleep 0.8
snap
wait

## sulogin reopens the tty given as an operand
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/sulogin /dev/tty
sleep 0.5
snap
type secret
keys Enter
sleep 0.8
snap
type exit
keys Enter
wait
