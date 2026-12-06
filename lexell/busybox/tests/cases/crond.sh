# crond cases. Every case runs in `ns`: a user/mount/IPC/pid namespace in which root is the calling user
# and uids 1..65536 are mapped too (so crond can setgroups/setuid to "daemon" and "bin"), with a private /dev,
# empty /var/run (mode 1777), /root and /var/spool/cron/crontabs. Pids and syslog times are masked by m().
# Cases that wait for a minute boundary say so in their title ([timeout=...]).
# The case works in a scratch directory of its own (its files carry times and pids): what it shows is its output.
ns() {
  local t; t=$(mktemp -d)
  mkdir "$t/dev" "$t/w"; for n in null zero urandom tty; do : > "$t/dev/$n"; done
  NSCRIPT="$PRE
$1" NSDIR="$t" BB_LINKS="$BB_LINKS" unshare --map-root-user --map-users=1:100000:65536 --map-groups=1:100000:65536 -m -i -p -f --mount-proc sh -c '
    for n in null zero urandom tty; do mount --bind /dev/$n $NSDIR/dev/$n; done
    mount --rbind $NSDIR/dev /dev; mount -t tmpfs none /var/run; chmod 1777 /var/run
    mount -t tmpfs none /root; mount -t tmpfs none /var/spool; mkdir -p /var/spool/cron/crontabs
    cd $NSDIR/w; eval "$NSCRIPT"; r=$?; cd /; rm -rf $NSDIR/w; exit $r' 2>&1
  local rc=$?; rm -rf "$t"; return $rc
}
PRE='
bb() { a=$1; shift; "$BB_LINKS/$a" "$@"; }
export SHELL=/bin/sh
CT=/var/spool/cron/crontabs
# m: masks pids and syslog times
m() { sed -E "s/pid +[0-9]+/pid N/; s/crond\[[0-9]+\]/crond[N]/; s/(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) [ 0-9][0-9] [0-9:]{8}/TS/g"; }
# ct USER: the crontab of USER from stdin
ct() { cat > $CT/$1; chmod 644 $CT/$1; }
# run SECONDS ARGS: crond for a few seconds in the foreground
run() { local s=$1; shift; timeout $s $BB_LINKS/crond "$@" 2>&1 | m; echo "rc=${PIPESTATUS[0]}"; }
# rcv SECONDS FILE: collects datagrams sent to /dev/log into FILE
rcv() { python3 -c "
import socket,os,sys,time
s=socket.socket(socket.AF_UNIX,socket.SOCK_DGRAM); s.bind(\"/dev/log\"); s.settimeout(0.1)
open(sys.argv[2]+\".ready\",\"w\").close()
end=time.time()+float(sys.argv[1]); f=open(sys.argv[2],\"w\")
while time.time()<end:
    try: f.write(repr(s.recv(65536))+\"\\n\"); f.flush()
    except socket.timeout: pass
" "$@" & for i in $(seq 100); do [ -e "$2.ready" ] && return; sleep 0.05; done; }
# waitfor FILE SECONDS: waits until FILE exists
waitfor() { local i=0; while [ ! -e "$1" ] && [ $i -lt $(($2*10)) ]; do sleep 0.1; i=$((i+1)); done; [ -e "$1" ] || echo "timeout waiting for $1"; }
'
## crond runs @reboot jobs as the crontab user with HOME, USER, LOGNAME and SHELL set
ns '
ct root <<'\''EOF'\''
@reboot echo "$LOGNAME $USER $HOME $SHELL $(pwd) $(id -u)" > /var/run/o1
EOF
ct daemon <<'\''EOF'\''
@reboot echo "$LOGNAME $USER $HOME $SHELL $(pwd) $(id -un) $(id -u) $(id -g)" > /var/run/o2
SHELL=/bin/bash
@reboot echo "$0 $SHELL" > /var/run/o3
EOF
run 2 -f -d 8
sleep 0.5; cat /var/run/o1 /var/run/o2 /var/run/o3
'
## crond -d N logs to standard error at level N
ns '
ct root <<'\''EOF'\''
# a comment
MAILTO=nobody
@reboot true
EOF
for l in 0 5 6 7 8 9 99; do echo "== -d $l"; run 1 -f -d $l | sed -E "s/user:root entry.*/user:root entry/"; done
'
## crond -l sets the level (and logs to syslog unless -d or -L)
ns '
ct root <<'\''EOF'\''
@reboot true
EOF
rcv 4 got.txt
run 1 -f -l 8
run 1 -f -l 9
run 1 -f -l 0
wait; m < got.txt
'
## crond -d and -l: the last one given sets the level
ns '
ct root <<'\''EOF'\''
@reboot true
EOF
echo "== -l 9 -d 8"; run 1 -f -l 9 -d 8
echo "== -d 8 -l 9"; run 1 -f -d 8 -l 9
echo "== -d 9 -l 8"; run 1 -f -d 9 -l 8
'
## crond rejects bad numbers and unknown options
ns '
for a in "-l x" "-d x" "-l -1" "-d" "-z" "-l" "-c" "-L"; do echo "== $a"; timeout 2 $BB_LINKS/crond -f $a 2>&1 | head -3 | m; echo "rc=${PIPESTATUS[0]}"; done
timeout 2 $BB_LINKS/crond --help 2>&1 | head -12
'
## crond -L FILE logs to a file (appended)
ns '
ct root <<'\''EOF'\''
@reboot true
EOF
timeout 1 $BB_LINKS/crond -f -L $PWD/crond.log -l 5; echo "rc=$?"
rm -f /var/run/crond.reboot
timeout 1 $BB_LINKS/crond -f -L $PWD/crond.log -l 8; echo "rc=$?"
m < crond.log
'
## crond -L with an unwritable file
ns '
ct root <<'\''EOF'\''
@reboot true
EOF
timeout 1 $BB_LINKS/crond -f -L /nonexistent/dir/log -l 8 2>&1 | m; echo "rc=${PIPESTATUS[0]}"
timeout 1 $BB_LINKS/crond -f -L /proc/version -l 8 2>&1 | m; echo "rc=${PIPESTATUS[0]}"
'
## crond -S and -b, -f and -b: the later wins
ns '
ct root <<'\''EOF'\''
@reboot true
EOF
rcv 3 got.txt
run 1 -f -L $PWD/crond.log -S -l 8
wait; m < got.txt; echo "log file:"; cat crond.log 2>&1
'
## crond -L overrides -S given earlier
ns '
ct root <<'\''EOF'\''
@reboot true
EOF
run 1 -f -S -L $PWD/crond.log -l 8; echo "log file:"; m < crond.log
'
## crond writes its messages to syslog with facility cron
ns '
ct root <<'\''EOF'\''
@reboot echo hi > /var/run/o
bad line
60 * * * * x
EOF
rcv 3 got.txt
run 1 -f
wait; m < got.txt
'
## crond with the dir -c DIR and a missing directory
ns '
rcv 3 got.txt
run 1 -f -c /nonexistent
run 1 -f -d 8 -c /nonexistent
run 1 -f -d 8 -c /etc/passwd
wait; m < got.txt
'
## crond parse errors in fields
ns '
ct root <<'\''EOF'\''
60 * * * * a
* 24 * * * b
* * 32 * * c
* * * 13 * d
* * * * 8 e
a * * * * f
1- * * * * g
1,2,, * * * * h
*/x * * * * i
5-3 * * * * j
-5 * * * * k
1-2-3 * * * * l
1/2/3 * * * * m
*/ * * * * n
 */0 * * * * o
EOF
run 1 -f -d 8
'
## crond field syntax matrix with the schedule dump at level 5
ns '
mk() { # FIELDS
  printf "%s echo x\n" "$@"
}
mk "0 0 * * *" "*/15 */6 * * *" "5-10 * * * *" "10-5 * * * *" "1,2,3 1,3 5 6 7" "0-59/7 * * * *" "59 23 31 12 6" "0 0 0 0 0" "0 0 1 1 sun" "0 0 1 jan mon" "0 0 1 JAN-MAR MON-FRI" "0 0 1 dec,jan sat-sun" "5-7/2,20-22 * * * *" "*/5,*/7 * * * *" "00 01 02 03 04" "1 2 3 4 5-" "1 2 3 4 5 6" "1 2 3 4 mon-" "1 2 3 4 mo" "1 2 3 4 monday" "1 2 3 4 x" "7 7 7 7 7" "* * * * 7" "* * * 0 *" "* * * 1-12 *" "* * 0 * *" "* * 1-31 * *" "*/2 */2 */2 */2 */2" "1-3/0 * * * *" "0-0 0-0 0-0 1-1 0-0" "0 0 1 */3 *" "* * * * */2" "0 0 29 2 *" "2147483647 * * * *" "4294967296 * * * *" "99999999999999999999 * * * *" "1 2 3 4294967297 5" > $CT/root
chmod 644 $CT/root
run 1 -f -d 5 | grep -v "^crond: crond (\|wakeup\|^crond: file\|^crond:  line"
'
## crond @special times
ns '
ct root <<'\''EOF'\''
@yearly echo yearly
@annually echo annually
@monthly echo monthly
@weekly echo weekly
@daily echo daily # with a comment
@midnight echo midnight
@hourly echo hourly   
@reboot echo reboot # kept
@Daily echo upper
@dailyx echo nope
@daily
@
@reboot
   @daily    spaced    out    command  
EOF
rm -f /var/run/crond.reboot
run 1 -f -d 5 | grep -v "^crond: crond (\|wakeup\|^crond: file\|^crond:  line"
'
## crond MAILTO, SHELL and PATH lines
ns '
ct root <<'\''EOF'\''
MAILTO=a@b
SHELL=/bin/bash
PATH=/x:/y
@reboot echo "1 $0" > /var/run/o1
MAILTO=
SHELL=
@reboot echo "2" > /var/run/o2
SHELL=/bin/sh
@reboot echo "3 $0" > /var/run/o3
SHELL=/nonexistent/sh
@reboot echo "4"
MAILTO=x SHELL=y PATH=z
@reboot echo "5"
EOF
mkdir -p $PWD/stub; printf "#!/bin/sh\ncat > $PWD/stub/mail.\$\$\n" > $PWD/stub/sendmail; chmod +x $PWD/stub/sendmail
PATH=$PWD/stub:$PATH run 2 -f -d 8
for f in o1 o2 o3; do echo "$f: $(cat /var/run/$f 2>&1)"; done
'
## crond ignores files of other owners, unknown users and names with a dot
ns '
touch /var/run/out; chmod 666 /var/run/out
for u in root daemon bin ghost daemon.bak .hidden; do printf "@reboot echo %s >> /var/run/out\n" $u > $CT/$u; chmod 644 $CT/$u; done
chown 1:1 $CT/bin
mkdir $CT/nobody
run 2 -f -d 7 | grep -v "^crond: crond ("
sort /var/run/out
'
## crond limits the lines of a user crontab
ns '
for i in $(seq 1 300); do echo "* * * * * job$i"; done > $CT/daemon
for i in $(seq 1 300); do echo "* * * * * job$i"; done > $CT/root
chmod 644 $CT/daemon $CT/root
run 3 -f -d 5 | grep -c "entry:"
run 3 -f -d 8 | grep -v "^crond: crond ("
'
## crond with a continued line and comment handling
ns '
printf '\''%s\n'\'' '\''# comment'\'' '\''  # indented comment'\'' '\''@reboot echo a \'\'' '\''   b >> /var/run/out # c'\'' '\''@reboot echo "x#y" >> /var/run/out'\'' '\''@reboot echo "tab	sep" >> /var/run/out'\'' > $CT/root
chmod 644 $CT/root
run 2 -f -d 5 | grep -v "^crond: crond ("
# the three @reboot jobs run at once: the order of their lines is not fixed
sort /var/run/out
'
## crond does not run @reboot jobs twice
ns '
ct root <<'\''EOF'\''
@reboot echo run >> /var/run/out
EOF
run 1 -f -d 8 | grep -c "USER root"
run 1 -f -d 8 | grep -c "USER root"
cat /var/run/out
ls /var/run | sort
'
## crond reports a job it cannot execute
ns '
ct root <<'\''EOF'\''
SHELL=/nonexistent/sh
@reboot echo hi
EOF
run 2 -f -d 8
rm -f /var/run/crond.reboot
rcv 3 got.txt
run 2 -f
wait; m < got.txt
'
## crond runs as a daemon and writes its pid file
ns '
ct root <<'\''EOF'\''
@reboot echo "$$" > /var/run/jobpid
EOF
rcv 4 got.txt
cd $CT; $BB_LINKS/crond; echo "rc=$?"
waitfor /var/run/crond.pid 5; waitfor /var/run/jobpid 5
pid=$(cat /var/run/crond.pid)
ls -l /proc/$pid/cwd /proc/$pid/fd/0 /proc/$pid/fd/1 /proc/$pid/fd/2 | sed "s/.*-> //"
ls /proc/$pid/fd | wc -l
awk "{print \$3, (\$5 == $pid ? \"sid=pid\" : \"sid!=pid\")}" /proc/$pid/stat
kill $pid; sleep 0.3
[ -d /proc/$pid ] && echo alive || echo gone
wait; m < got.txt
'
## crond mail: the output of a MAILTO job is passed to sendmail [timeout=150]
ns '
ct root <<'\''EOF'\''
MAILTO=someone@example.org
@reboot echo "job output"; echo "to stderr" >&2
@reboot true
EOF
mkdir -p $PWD/stub; printf '\''#!/bin/sh\nid -u > %s/stub/mail.args\necho "$@" >> %s/stub/mail.args\ncat > %s/stub/mail.txt\n'\'' $PWD $PWD $PWD > $PWD/stub/sendmail; chmod +x $PWD/stub/sendmail
PATH=$PWD/stub:$PATH timeout 100 $BB_LINKS/crond -f -d 8 2>&1 | m &
waitfor $PWD/stub/mail.txt 90
sleep 0.5; kill $(cat /var/run/crond.pid); wait
cat $PWD/stub/mail.args $PWD/stub/mail.txt; ls /var/spool/cron
'
## crond fires jobs at the minute boundary and notes a job still running [timeout=200]
ns '
touch /var/run/out; chmod 666 /var/run/out
ct root <<'\''EOF'\''
* * * * * echo "fired" >> /var/run/out
* * * * * sleep 62
0 3 31 2 * echo never >> /var/run/out
EOF
ct daemon <<'\''EOF'\''
* * * * * echo "daemon $(id -u)" >> /var/run/out
EOF
timeout 140 $BB_LINKS/crond -f -d 8 2>&1 | m &
waitfor /var/run/crond.pid 5
# the second boundary: the sleep job is still running
n=0; while [ $n -lt 1300 ] && [ $(grep -c fired /var/run/out 2>/dev/null || echo 0) -lt 2 ]; do sleep 0.1; n=$((n+1)); done
sleep 1; kill $(cat /var/run/crond.pid); wait
sort /var/run/out | uniq -c
'
## crond picks up a changed crontab and cron.update [timeout=250]
ns '
touch /var/run/out; chmod 666 /var/run/out
ct root <<'\''EOF'\''
* * * * * echo "first" >> /var/run/out
EOF
timeout 190 $BB_LINKS/crond -f -d 8 2>&1 | m > crond.log &
waitfor /var/run/crond.pid 5
n=0; while [ ! -e /var/run/out ] && [ $n -lt 900 ]; do sleep 0.1; n=$((n+1)); done
sleep 1
ct root <<'\''EOF'\''
* * * * * echo "second" >> /var/run/out
EOF
echo root > $CT/cron.update
n=0; while ! grep -q second /var/run/out 2>/dev/null && [ $n -lt 900 ]; do sleep 0.1; n=$((n+1)); done
sleep 1; kill $(cat /var/run/crond.pid); wait
sort /var/run/out; ls $CT; grep -c "USER root" crond.log
'
## crond dies of HUP and TERM: it catches no signal and leaves its pid file
ns '
for s in HUP TERM USR1; do
  $BB_LINKS/crond -f -d 8 2>err.$s & p=$!
  waitfor /var/run/crond.pid 5
  kill -$s $p; wait $p; echo "$s rc=$?"
  ls /var/run; rm -f /var/run/crond.pid
  m < err.$s
done
'
