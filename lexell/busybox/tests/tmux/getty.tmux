## getty prompts, login authenticates, the shell runs and utmp has the user
$ bash "$BB_TMUX_DIR/login_prep.sh"
run script -qec "export BB_SECURETTY_TTY=1; exec unshare -rm bash $BB_TMUX_DIR/ns_run.sh /bin/env LD_PRELOAD=/lib/sg.so /bin/getty -l /bin/login -t 20 -- 0 -" /dev/null
sleep 0.8
snap
type alice
keys Enter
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

## getty -n leaves the user name to login
$ bash "$BB_TMUX_DIR/login_prep.sh"
run script -qec "export BB_SECURETTY_TTY=1; exec unshare -rm bash $BB_TMUX_DIR/ns_run.sh /bin/env LD_PRELOAD=/lib/sg.so /bin/getty -n -t 20 -- 0 -" /dev/null
sleep 0.5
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

## getty -i suppresses /etc/issue
$ bash "$BB_TMUX_DIR/login_prep.sh"
run script -qec "export BB_SECURETTY_TTY=1; exec unshare -rm bash $BB_TMUX_DIR/ns_run.sh /bin/env LD_PRELOAD=/lib/sg.so /bin/getty -i -t 20 -- 0 -" /dev/null
sleep 0.5
snap
type carol
keys Enter
sleep 0.3
snap
keys C-c
wait

## getty -f shows another issue file
$ bash "$BB_TMUX_DIR/login_prep.sh"
$ printf 'Custom issue %%m\n' > "$(dirname "$PWD")/root/etc/issue2"
run script -qec "export BB_SECURETTY_TTY=1; exec unshare -rm bash $BB_TMUX_DIR/ns_run.sh /bin/env LD_PRELOAD=/lib/sg.so /bin/getty -f /etc/issue2 -t 20 -- 0 -" /dev/null
sleep 0.5
snap
type alice
keys Enter
sleep 0.3
keys C-c
wait

## getty -t 1 times out at the prompt and exits 0
$ bash "$BB_TMUX_DIR/login_prep.sh"
run script -qec "export BB_SECURETTY_TTY=1; exec unshare -rm bash $BB_TMUX_DIR/ns_run.sh /bin/getty -t 1 -- 0 -" /dev/null
sleep 2
snap
wait

## getty rejects a bad speed
run bb getty 9999 -
wait

## getty accepts the speed first (BSD style)
$ bash "$BB_TMUX_DIR/login_prep.sh"
run script -qec "export BB_SECURETTY_TTY=1; exec unshare -rm bash $BB_TMUX_DIR/ns_run.sh /bin/getty -i -t 20 -- 9600 -" /dev/null
sleep 0.5
snap
keys C-c
wait
