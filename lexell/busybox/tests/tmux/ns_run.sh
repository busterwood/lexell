#!/bin/bash
# ns_run.sh: enter a private mount namespace, bind /dev into the chroot built
# by login_prep.sh (ttyname(0) needs /dev/pts) and exec the command inside it.
# Run as: run unshare -rmpf bash "$BB_TMUX_DIR/ns_run.sh" CMD ARGS...
set -e
R=$(dirname "$PWD")/root
if [ -n "$BB_SECURETTY_TTY" ]; then
    # The pty number differs between the two sides' runs; let root log in on
    # the tty this side actually got (getty/login require it in securetty).
    t=$(readlink /proc/self/fd/0)
    printf '%s\n' "${t#/dev/}" > "$R/etc/securetty"
fi
mount --rbind /dev "$R/dev"
mount --rbind /proc "$R/proc"
exec chroot "$R" "$@"
