## crontab replaces from a file [root]
mkdir c; printf '* * * * * echo hi\n' > in; bb crontab -c c in; echo "rc=$?"; ls c; cat c/root; cat c/cron.update
## crontab replaces from stdin [root]
mkdir c; printf '5 4 * * * job\n' | bb crontab -c c -; echo "rc=$?"; cat c/root
## crontab replace overwrites [root]
mkdir c; echo old > c/root; printf 'new\n' > in; bb crontab -c c in; cat c/root
## crontab update file accumulates [root]
mkdir c; printf 'a\n' > in; bb crontab -c c in; bb crontab -c c in; cat c/cron.update
## crontab list [root]
mkdir c; echo 'job line' > c/root; bb crontab -c c -l; echo "rc=$?"
## crontab list without a crontab [root]
mkdir c; bb crontab -c c -l; echo "rc=$?"
## crontab delete [root]
mkdir c; echo job > c/root; bb crontab -c c -r; echo "rc=$?"; ls c; cat c/cron.update
## crontab delete with -d [root]
mkdir c; echo job > c/root; bb crontab -c c -d; echo "rc=$?"; ls c
## crontab delete without a crontab [root]
mkdir c; bb crontab -c c -r; echo "rc=$?"; ls c
## crontab for another user [root]
mkdir c; printf 'x\n' > in; bb crontab -c c -u root in; echo "rc=$?"; ls c
## crontab unknown user [root]
mkdir c; printf 'x\n' > in; bb crontab -c c -u nosuchuser99 in; echo "rc=$?"
## crontab list for a user [root]
mkdir c; echo mine > c/daemon; bb crontab -c c -u daemon -l; echo "rc=$?"
## crontab missing directory [root]
bb crontab -c nonexistent -l; echo "rc=$?"
## crontab directory is a file [root]
: > c; bb crontab -c c -l; echo "rc=$?"
## crontab missing input file [root]
mkdir c; bb crontab -c c nonexistent; echo "rc=$?"
## crontab unwritable directory [root]
mkdir c; chmod 555 c; printf 'x\n' > in; bb crontab -c c in; echo "rc=$?"
## crontab edit with a failing identity change [root]
mkdir c; echo job > c/root; EDITOR=true bb crontab -c c -e; echo "rc=$?"; ls c
## crontab no arguments [root]
mkdir c; bb crontab -c c; echo "rc=$?"
## crontab two operations [root]
mkdir c; bb crontab -c c -l -r; echo "rc=$?"
## crontab list and edit [root]
mkdir c; bb crontab -c c -l -e; echo "rc=$?"
## crontab too many operands [root]
mkdir c; bb crontab -c c a b; echo "rc=$?"
## crontab file with list is an error [root]
mkdir c; bb crontab -c c -l file; echo "rc=$?"
## crontab bad option [root]
bb crontab -z; echo "rc=$?"
## crontab --help [root]
bb crontab --help; echo "rc=$?"
## crontab empty stdin [root]
mkdir c; : | bb crontab -c c -; echo "rc=$?"; ls -l c | awk '{print $5, $9}'
## crontab large file [root]
mkdir c; seq 1 20000 > in; bb crontab -c c in; wc -c < c/root
## crontab file permissions [root]
mkdir c; printf 'x\n' > in; bb crontab -c c in; stat -c '%a' c/root c/cron.update
## crontab as a plain user needs the suid bit
printf 'x\n' > in; bb crontab in; echo "rc=$?"
## crontab as a plain user listing
bb crontab -l; echo "rc=$?"
## crontab as a plain user with a directory
mkdir c; bb crontab -c c -l; echo "rc=$?"
