# sulogin's non-interactive paths: a password prompt on a pipe, the timeout,
# the tty operand and the suid-drop applet's usage. A private /etc holds the
# fixtures (every case is in a user+mount namespace).
mkdir -p fx
HASH='$5$abcdefghijklmnop$i7zHaTeYqXlesRXJ8dXj6o.MEFQdzfIJpJpcWAtszs6'
printf 'root:x:0:0:root:/root:/bin/sh\n' > fx/passwd
printf 'root:x:0:\n' > fx/group
printf 'root:%s:19000:0:99999:7:::\n' "$HASH" > fx/shadow
ns() {
  { echo 'set +e'
    echo 'bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }'
    echo 'mount -t tmpfs tmpfs /etc || exit 99'
    echo 'cp -a fx/. /etc/'
    echo 'chmod 640 /etc/shadow'
    cat
  } > .ns.sh
  unshare -rm bash .ns.sh
}

## sulogin -x shows usage
bb sulogin -x
## sulogin -t without an argument shows usage
bb sulogin -t
## sulogin with a bad timeout
bb sulogin -t abc
## sulogin --help
bb sulogin --help

## sulogin with the right password execs SUSHELL
ns <<'EOS'
export SUSHELL=/bin/echo
printf 'secret\n' | bb sulogin; echo "rc=$?"
EOS
## sulogin with a wrong password reports it, then ^D leaves with 0
ns <<'EOS'
export SUSHELL=/bin/echo
printf 'wrong\n' | bb sulogin; echo "rc=$?"
EOS
## sulogin with EOF at the prompt leaves with 0
ns <<'EOS'
export SUSHELL=/bin/echo
bb sulogin < /dev/null; echo "rc=$?"
EOS
## sulogin -t 1 times out and leaves with 0
ns <<'EOS'
export SUSHELL=/bin/echo
( sleep 2 ) | bb sulogin -t 1; echo "rc=$?"
EOS
## sulogin with an empty root password skips the prompt
ns <<'EOS'
printf 'root::19000:0:99999:7:::\n' > /etc/shadow
export SUSHELL=/bin/echo
bb sulogin < /dev/null; echo "rc=$?"
EOS
## a malformed shadow record is reported and the user gets a fake check
ns <<'EOS'
printf 'root:19000:0:99999:7:::\n' > /etc/shadow
export SUSHELL=/bin/echo
printf 'secret\n' | bb sulogin; echo "rc=$?"
EOS
## sulogin sets HOME, SHELL, USER and LOGNAME for the shell
ns <<'EOS'
export SUSHELL=/bin/sh
printf 'secret\necho "u=$USER l=$LOGNAME h=$HOME s=$SHELL"\nexit\n' | bb sulogin
echo "rc=$?"
EOS
## sulogin -p starts a login shell (argv[0] is "-sh")
ns <<'EOS'
export SUSHELL=/bin/sh
printf 'secret\necho "zero=$0"\nexit\n' | bb sulogin -p
echo "rc=$?"
EOS
## sulogin reopens the tty named as an operand
ns <<'EOS'
export SUSHELL=/bin/echo
bb sulogin /dev/null; echo "rc=$?"
EOS
## sulogin without a root entry dies
ns <<'EOS'
: > /etc/passwd
bb sulogin; echo "rc=$?"
EOS
