## login authenticates a user, prints motd, runs the shell and fills utmp
$ bash "$BB_TMUX_DIR/login_prep.sh"
run BB_SECURETTY_TTY=1 unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/login -- alice
sleep 0.5
snap
type secret
keys Enter
sleep 0.8
snap
type who | sed -e 's,pts/[0-9]*,pts/N,' -e 's,pts/N.*,pts/N,'
keys Enter
sleep 0.3
snap
type exit
keys Enter
wait

## login -h records the host in utmp
$ bash "$BB_TMUX_DIR/login_prep.sh"
run BB_SECURETTY_TTY=1 unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/login -h remotehost -- alice
sleep 0.5
type secret
keys Enter
sleep 0.8
type who | sed -e 's,pts/[0-9]*,pts/N,' -e 's,pts/N.*,pts/N,'
keys Enter
sleep 0.3
snap
type exit
keys Enter
wait

## login -f skips authentication and runs the pre-suid script
$ bash "$BB_TMUX_DIR/login_prep.sh"
run BB_SECURETTY_TTY=1 unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so LOGIN_PRE_SUID_SCRIPT=/bin/prel /bin/login -f root
sleep 0.8
snap
type echo "user=$USER home=$HOME"
keys Enter
sleep 0.3
snap
type exit
keys Enter
wait

## login -p preserves the environment; without it TERM only survives
$ bash "$BB_TMUX_DIR/login_prep.sh"
run BB_SECURETTY_TTY=1 unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so FOO=bar TERM=dumb /bin/login -f root
sleep 0.8
type echo "foo=[$FOO] term=[$TERM]"
keys Enter
sleep 0.3
snap
type exit
keys Enter
wait

## login -p keeps FOO
$ bash "$BB_TMUX_DIR/login_prep.sh"
run BB_SECURETTY_TTY=1 unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so FOO=bar /bin/login -p -f root
sleep 0.8
type echo "foo=[$FOO]"
keys Enter
sleep 0.3
snap
type exit
keys Enter
wait

## login honors /etc/nologin for a non-root user
$ bash "$BB_TMUX_DIR/login_prep.sh" nologin
run BB_SECURETTY_TTY=1 unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/login -- bob
sleep 0.5
type secret
keys Enter
wait
snap

## login refuses root on a tty missing from /etc/securetty
$ bash "$BB_TMUX_DIR/login_prep.sh" insecure
run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/login -- root
sleep 3.5
snap
keys C-c
wait

## login wrong password then the right one
$ bash "$BB_TMUX_DIR/login_prep.sh"
run BB_SECURETTY_TTY=1 unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/login -- alice
sleep 0.5
type wrong
keys Enter
sleep 3.5
snap
type alice
keys Enter
sleep 0.3
type secret
keys Enter
sleep 0.8
snap
type exit
keys Enter
wait

## login fake-checks an unknown user (and asks for a password)
$ bash "$BB_TMUX_DIR/login_prep.sh"
run BB_SECURETTY_TTY=1 unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/login -- nobody
sleep 0.5
snap
type x
keys Enter
sleep 3.5
snap
keys C-c
wait

## LOGIN_TIMEOUT ends the username prompt with the timeout message
$ bash "$BB_TMUX_DIR/login_prep.sh"
run BB_SECURETTY_TTY=1 unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LOGIN_TIMEOUT=1 /bin/login
sleep 2.5
snap
wait

## LOGIN_TIMEOUT also fires while the password is being typed
$ bash "$BB_TMUX_DIR/login_prep.sh"
run BB_SECURETTY_TTY=1 unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LOGIN_TIMEOUT=1 /bin/login -- alice
sleep 2.5
snap
wait

## login -f respects .hushlogin in the home directory
$ bash "$BB_TMUX_DIR/login_prep.sh" hushlogin
run BB_SECURETTY_TTY=1 unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" /bin/env LD_PRELOAD=/lib/sg.so /bin/login -f root
sleep 0.8
snap
type exit
keys Enter
wait
