## chroot no arguments
bb chroot; echo "rc=$?"
## chroot as non-root
bb chroot / true; echo "rc=$?"
## chroot missing directory [root]
bb chroot nodir true; echo "rc=$?"
## chroot a file [root]
: > f; bb chroot f true; echo "rc=$?"
## chroot to / runs program [root]
bb chroot / /bin/sh -c 'echo hi'; echo "rc=$?"
## chroot passes arguments [root]
bb chroot / /bin/sh -c 'echo "$0 $1 $2"' a b; echo "rc=$?"
## chroot exit status of program [root]
bb chroot / /bin/sh -c 'exit 7'; echo "rc=$?"
## chroot changes directory to / [root]
mkdir d; cd d; bb chroot / /bin/sh -c 'pwd'
## chroot program not found [root]
bb chroot / /nonexistent-program; echo "rc=$?"
## chroot program not found in PATH [root]
bb chroot / nonexistent-program-xyz; echo "rc=$?"
## chroot program not executable [root]
bb chroot / /etc/passwd; echo "rc=$?"
## chroot program is a directory [root]
bb chroot / /etc; echo "rc=$?"
## chroot default shell with SHELL [root]
echo 'echo shell-ran' | SHELL=/bin/sh bb chroot / 2>&1 | sed -E 's/process group \([0-9]+\)/process group (PID)/'; echo "rc=${PIPESTATUS[1]}"
## chroot default shell with SHELL missing [root]
SHELL=/nonexistent-shell bb chroot / < /dev/null; echo "rc=$?"
## chroot default shell empty SHELL [root]
echo 'echo shell-ran' | SHELL= bb chroot / 2>&1 | sed -E 's/process group \([0-9]+\)/process group (PID)/'; echo "rc=${PIPESTATUS[1]}"
## chroot default shell unset SHELL [root]
(unset SHELL; echo 'echo shell-ran' | bb chroot / 2>&1 | head -3 | sed -E 's/process group \([0-9]+\)/process group (PID)/'); echo done
## chroot with -- program [root]
bb chroot / -- /bin/true; echo "rc=$?"
## chroot option as program [root]
bb chroot / -x; echo "rc=$?"
## chroot program from PATH [root]
bb chroot / true; echo "rc=$?"
## chroot env passes through [root]
FOO=bar bb chroot / /bin/sh -c 'echo $FOO'
## chroot stdin passes through [root]
echo data | bb chroot / /bin/cat
## chroot output flushed before exec [root]
bb chroot / /bin/sh -c 'echo out'; echo after
## chroot empty directory name [root]
bb chroot '' true; echo "rc=$?"
## chroot symlink to dir [root]
ln -s / l; bb chroot l /bin/true; echo "rc=$?"
## chroot to unreadable dir [root]
mkdir d; chmod 000 d; bb chroot d true; echo "rc=$?"; chmod 755 d
## chroot into empty dir [root]
mkdir d; bb chroot d /bin/true; echo "rc=$?"
## chroot into empty dir with default shell [root]
mkdir d; SHELL=/bin/sh bb chroot d; echo "rc=$?"
