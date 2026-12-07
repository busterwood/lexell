## passwd changes root's target password interactively
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/passwd alice
sleep 0.5
snap
type 'N3w!secret9'
keys Enter
sleep 0.2
snap
type 'N3w!secret9'
keys Enter
sleep 0.5
snap
wait

## passwd warns root about a weak password but accepts it
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/passwd alice
sleep 0.5
type abc
keys Enter
sleep 0.2
snap
type abc
keys Enter
sleep 0.5
snap
wait

## passwd reports a mismatch and leaves the password unchanged
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/passwd alice
sleep 0.5
type newsecret
keys Enter
sleep 0.2
snap
type other
keys Enter
sleep 0.5
snap
wait

## passwd -l locks an account and -l again says it is locked
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/sh -c '/bin/passwd -l alice; echo rc=$?; /bin/cat /etc/shadow | /bin/sed -e "s/:[0-9][0-9]*:/:DATE:/"'
sleep 0.8
snap
wait

## passwd -l on an already locked account fails
$ bash "$BB_TMUX_DIR/login_prep.sh" locked
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/passwd -l alice
sleep 0.5
snap
wait

## passwd -u on an unlocked account fails
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/passwd -u alice
sleep 0.5
snap
wait

## passwd -u unlocks a locked account
$ bash "$BB_TMUX_DIR/login_prep.sh" locked
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/sh -c '/bin/passwd -u alice; echo rc=$?; /bin/cat /etc/shadow | /bin/sed -e "s/:[0-9][0-9]*:/:DATE:/"'
sleep 0.8
snap
wait

## passwd -d deletes a password (one that is in /etc/passwd, not shadow)
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/sh -c '/bin/passwd -d dave; echo rc=$?; /bin/grep dave /etc/passwd; /bin/cat /etc/shadow | /bin/sed -e "s/:[0-9][0-9]*:/:DATE:/"'
sleep 0.8
snap
wait

## passwd -d deletes a shadow password
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/sh -c '/bin/passwd -d alice; echo rc=$?; /bin/grep alice /etc/passwd; /bin/cat /etc/shadow | /bin/sed -e "s/:[0-9][0-9]*:/:DATE:/"'
sleep 0.8
snap
wait

## passwd -l without a user shows usage
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/passwd -l
sleep 0.5
snap
wait

## passwd for an unknown user dies
$ bash "$BB_TMUX_DIR/login_prep.sh"
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/passwd -d nosuch
sleep 0.5
snap
wait
