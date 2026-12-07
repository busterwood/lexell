# Logging cases. The real /dev/log is journald's socket, so every case runs in `ns`: a user, mount and
# IPC namespace with a private /dev (null, zero, urandom, tty) and an empty /var/run (so syslogd's /dev/log,
# pidfile and its SysV shared memory/semaphores are private to the case). Times are masked by ts(), pids and
# build dates by the sed expressions; the host name is the same on both sides.
# The case works in a scratch directory of its own (its files carry times and pids): what it shows is
# its output.
ns() {
  local t; t=$(mktemp -d)
  mkdir "$t/dev" "$t/w"; for n in null zero urandom tty; do : > "$t/dev/$n"; done
  NSCRIPT="$PRE
$1" NSDIR="$t" BB_LINKS="$BB_LINKS" unshare -rmipf --mount-proc${NETNS:+ -n} sh -c '
    for n in null zero urandom tty; do mount --bind /dev/$n $NSDIR/dev/$n; done
    mount --rbind $NSDIR/dev /dev; mount -t tmpfs none /var/run
    [ -n "$NETNS" ] && ip link set lo up
    cd $NSDIR/w; eval "$NSCRIPT"; r=$?; cd /; rm -rf $NSDIR/w; exit $r' 2>&1
  local rc=$?; rm -rf "$t"; return $rc
}
PRE='
bb() { a=$1; shift; "$BB_LINKS/$a" "$@"; }
ts() { sed -E "s/(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) [ 0-9][0-9] [0-9:]{8}/TS/g; s/BusyBox v1.39.0.git \([^)]*\)/BusyBox v1.39.0.git (DATE)/"; }
# send MSG...: datagrams to /dev/log (backslash escapes are decoded)
send() { python3 -c "
import socket,sys
s=socket.socket(socket.AF_UNIX,socket.SOCK_DGRAM); s.connect(\"/dev/log\")
for m in sys.argv[1:]: s.send(m.encode().decode(\"unicode_escape\").encode(\"latin1\"))
" "$@"; }
# up: waits for syslogd (its pidfile is written after its first message)
up() { for i in $(seq 200); do [ -e /var/run/syslogd.pid ] && return; sleep 0.05; done; echo "syslogd did not start"; }
# sync FILE: sends a marker and waits until syslogd wrote it to FILE
sync() { send "<14>SYNCMARK"; for i in $(seq 200); do grep -q SYNCMARK "$1" 2>/dev/null && return; sleep 0.05; done; echo "no sync"; }
# stop PID: SIGTERM and wait
stop() { kill -TERM $1; wait $1; echo "rc=$?"; }
# rcv SECONDS FILE: collects datagrams sent to /dev/log into FILE (the receiver is the socket owner)
rcv() { python3 -c "
import socket,os,sys,time
p=\"/dev/log\"
s=socket.socket(socket.AF_UNIX,socket.SOCK_DGRAM); s.bind(p); s.settimeout(0.1)
open(sys.argv[2]+\".ready\",\"w\").close()
end=time.time()+float(sys.argv[1]); f=open(sys.argv[2],\"w\")
while time.time()<end:
    try: f.write(repr(s.recv(65536))+\"\\n\"); f.flush()
    except socket.timeout: pass
" "$@" & for i in $(seq 100); do [ -e "$2.ready" ] && return; sleep 0.05; done; }
'
## syslogd logs to a file and exits on TERM
ns '
"$BB_LINKS"/syslogd -n -O out & p=$!
up
bb logger hello
bb logger -p daemon.err -t tg "two words"
sync out
stop $p
ts < out
ls /var/run | wc -l
'
## syslogd -S makes smaller output
ns '
"$BB_LINKS"/syslogd -n -S -O out & p=$!
up
bb logger small
sync out
stop $p
ts < out
'
## syslogd -t strips client timestamps
ns '
"$BB_LINKS"/syslogd -n -t -O out & p=$!
up
send "<14>Jan 18 00:11:22 old stamp" "<14>no stamp"
sync out
stop $p
ts < out
'
## syslogd keeps client timestamps otherwise
ns '
"$BB_LINKS"/syslogd -n -O out & p=$!
up
send "<14>Jan 18 00:11:22 old stamp" "<14>Jan 18 00:11:2x bad stamp" "<14>Jan  8 00:11:22 padded" "Jan 18 00:11:22 no prio"
sync out
stop $p
cat out | sed -E "s/^[A-Z][a-z]{2} [ 0-9][0-9] [0-9:]{8}/TS/;s/^TS //" | head -0; grep -v "syslogd\|SYNC" out | sed -E "s/ [^ ]+ (user|kern)/ HOST \1/"
'
## syslogd -l limits the priority [timeout=30]
ns '
for l in 1 4 5 8; do "$BB_LINKS"/syslogd -n -l $l -O out$l & p=$!
up
send "<8>emerg" "<9>alert" "<10>crit" "<11>err" "<12>warn" "<13>notice" "<14>info" "<15>debug"
sync out$l
stop $p
rm -f /var/run/syslogd.pid
echo "l=$l"; ts < out$l | cut -d" " -f3-; done
'
## syslogd -D drops duplicates
ns '
"$BB_LINKS"/syslogd -n -D -O out & p=$!
up
send "<14>a" "<14>a" "<14>a" "<14>b" "<14>a" "<14>a"
sync out
stop $p
ts < out | cut -d" " -f3-
'
## syslogd without -D keeps duplicates
ns '
"$BB_LINKS"/syslogd -n -O out & p=$!
up
send "<14>a" "<14>a"
sync out
stop $p
ts < out | cut -d" " -f3-
'
## syslogd parses the priority prefix
ns '
"$BB_LINKS"/syslogd -n -O out & p=$!
up
send "<5>kern.notice" "<13>user" "<14>x" "<abc>junk" "<>empty" "<9999>big" "<5 >space" "<-1>neg" "<+5>plus" "<005>zeros" "<4294967295>max" "<4294967296>over" "<12" "no prefix" "<7>>"
sync out
stop $p
ts < out | cut -d" " -f3- | grep -v SYNC
'
## syslogd escapes control characters
ns '
"$BB_LINKS"/syslogd -n -O out & p=$!
up
send "<14>a\x01b\x1fc\x7fd\ne\tf\rg" "<14>caf\xc3\xa9"
sync out
stop $p
ts < out | cut -d" " -f3- | cat -v | grep -v SYNC
'
## syslogd splits a datagram at NUL bytes
ns '
"$BB_LINKS"/syslogd -n -O out & p=$!
up
send "<14>a\x00b\x00\x00c\x00" "<14>trail\n\x00\n"
sync out
stop $p
ts < out | cut -d" " -f3- | grep -v SYNC
'
## syslogd cuts long messages at 255 bytes
ns '
"$BB_LINKS"/syslogd -n -O out & p=$!
up
python3 -c "
import socket
s=socket.socket(socket.AF_UNIX,socket.SOCK_DGRAM); s.connect(\"/dev/log\")
for n in (200,240,246,247,250,254,255,256,300,1000): s.send(b\"<14>\"+b\"z\"*n)
"
sync out
stop $p
ts < out | awk "{print length(\$0)}" | sort -n | uniq -c
'
## syslogd facility.priority names
ns '
"$BB_LINKS"/syslogd -n -O out & p=$!
up
for f in 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 100; do send "<$((f*8+3))>f$f"; done
sync out
stop $p
ts < out | cut -d" " -f3- | grep -v SYNC | cut -c1-20
'
## syslogd -O - writes to standard output
ns '
"$BB_LINKS"/syslogd -n -O - > stdout.txt & p=$!
up
bb logger hi
sync stdout.txt
stop $p
ts < stdout.txt
'
## syslogd rotates the log file
ns '
big=$(head -c 200 /dev/zero | tr "\0" z)
"$BB_LINKS"/syslogd -n -O out -s 1 -b 3 & p=$!
up
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do send "<14>msg $i $big"; done
sync out
stop $p
for f in out out.0 out.1 out.2 out.3; do [ -f $f ] && echo "$f: $(wc -l < $f) lines, first: $(head -1 $f | ts | cut -c1-40)"; done
'
## syslogd -b 0 purges instead of rotating
ns '
big=$(head -c 200 /dev/zero | tr "\0" z)
"$BB_LINKS"/syslogd -n -O out -s 1 -b 0 & p=$!
up
for i in 1 2 3 4 5 6 7 8 9 10; do send "<14>msg $i $big"; done
sync out
stop $p
ls out*; wc -l < out
'
## syslogd -s 0 never rotates
ns '
big=$(head -c 200 /dev/zero | tr "\0" z)
"$BB_LINKS"/syslogd -n -O out -s 0 & p=$!
up
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do send "<14>msg $i $big"; done
sync out
stop $p
ls out*; wc -l < out
'
## syslogd option errors
ns '
bb syslogd -n -l 9; echo rc=$?
bb syslogd -n -l 0; echo rc=$?
bb syslogd -n -l x; echo rc=$?
bb syslogd -n -s x; echo rc=$?
bb syslogd -n -s 2097152; echo rc=$?
bb syslogd -n -b 100; echo rc=$?
bb syslogd -n -C3; echo rc=$?
bb syslogd -n -Cx; echo rc=$?
bb syslogd -n -C99999999999; echo rc=$?
bb syslogd -n extra 2>&1 | head -2; echo rc=${PIPESTATUS[0]}
bb syslogd -z 2>&1 | head -2; echo rc=${PIPESTATUS[0]}
bb syslogd -n -f nofile; echo rc=$?
bb syslogd -n -R 2>&1 | head -2
'
## syslogd -m is accepted
ns '
"$BB_LINKS"/syslogd -n -m 5 -O out & p=$!
up
sync out
stop $p
ts < out | cut -d" " -f3-
'
## syslogd unwritable log file falls back to standard error
ns '
"$BB_LINKS"/syslogd -n -O /nonexistent/dir/out 2>err.txt & p=$!
up
bb logger "to stderr"
sleep 0.3
stop $p
ts < err.txt
"$BB_LINKS"/syslogd -n -O /tmp 2>err2.txt & p=$!
up
bb logger "to stderr 2"
sleep 0.3
stop $p
ts < err2.txt
'
## syslogd -O to /dev/null
ns '
"$BB_LINKS"/syslogd -n -O /dev/null & p=$!
up
bb logger x
sleep 0.2
stop $p; ls /var/run | wc -l
'
## syslogd exits on INT
ns '
"$BB_LINKS"/syslogd -n -O out & p=$!
up
kill -INT $p; wait $p; echo rc=$?
ts < out
'
## syslogd ignores HUP and keeps running
ns '
"$BB_LINKS"/syslogd -n -O out & p=$!
up
kill -HUP $p; sleep 0.2
bb logger after-hup
sync out
stop $p
ts < out | cut -d" " -f3- | grep -v SYNC
'
## syslogd replaces an existing /dev/log socket
ns '
"$BB_LINKS"/syslogd -n -O o1 & p1=$!
up
rm /var/run/syslogd.pid
"$BB_LINKS"/syslogd -n -O o2 & p2=$!
up
bb logger who
sync o2
kill $p1 $p2; wait $p1; wait $p2
grep -c "who" o1 o2; ls -l /dev/log | cut -c1-10
'
## syslogd follows a /dev/log symlink
ns '
rm /dev/log; ln -s $PWD/mylog /dev/log
"$BB_LINKS"/syslogd -n -O out & p=$!
up
ls -l /dev/log | sed "s/.*-> //;s#$PWD#PWD#"
ls -l mylog | cut -c1-10
stop $p
'
## syslogd runs as a daemon and writes its pidfile
ns '
bb syslogd -O $PWD/out; echo rc=$?
up
pid=$(cat /var/run/syslogd.pid)
cut -d" " -f2-3 /proc/$pid/stat
ls -l /proc/$pid/cwd | sed "s/.*-> //"
ls -l /proc/$pid/fd/1 /proc/$pid/fd/2 | sed "s/.*-> //"
bb logger from daemon
sync out
kill -TERM $pid
for i in $(seq 100); do [ -d /proc/$pid ] || break; sleep 0.05; done
[ -d /proc/$pid ] && echo "still alive" || echo gone
ls /var/run
ts < out | cut -d" " -f3-
'
## syslogd -K without /dev/kmsg
ns '
bb syslogd -n -K; echo rc=$?
'
## syslogd -K with an unwritable /dev/kmsg
ns '
: > /dev/kmsg; mount --bind /dev/kmsg /dev/kmsg 2>/dev/null; chmod 000 /dev/kmsg; bb syslogd -n -K; echo rc=$?
'
## syslogd config file selects files by facility and priority
ns '
cat > conf <<'\''CF'\''
# comment
kern.*                          kern.log
mail.*;news.err                 mailnews.log
*.=info;*.=notice;mail.none     misc.log
*.warn                          warn.log
auth,authpriv.*                 auth.log
local0.!err                     l0.log
daemon.!=err                    dae.log
user.*                          out
CF
"$BB_LINKS"/syslogd -n -f conf -O out & p=$!
up
for m in 5 6 13 14 11 12 22 23 30 28 31 38 36 52 50 58 83 82 128 130 131 133 134 136; do send "<$m>m$m"; done
sync out
stop $p
for f in kern.log mailnews.log misc.log warn.log auth.log l0.log dae.log out; do echo "--- $f"; sed -E "s/^[A-Z][a-z]{2} [ 0-9][0-9] [0-9:]{8} [^ ]+ //" $f 2>&1 | grep -v "SYNC\|syslogd" | sort; done
'
## syslogd config file errors
ns '
bad() { printf "%s\n" "$1" > c2; timeout 1 $BB_LINKS/syslogd -n -f c2 -O out2 2>&1; echo "rc=$?"; }
bad "kern.* "
bad "kern.*  f extra"
bad "kern f"
bad "bogus.* f"
bad "kern.bogus f"
bad "kern. f"
bad "kern.*;mail f"
bad "kern,,mail.* f"
bad "   "
bad "*.*;*.none f1"
printf "kern.*\tlf1  # trailing\n\n#only\n" > c3; timeout 1 $BB_LINKS/syslogd -n -f c3 -O out2; echo rc=$?
bad "kern.*   f \\
  extra"
'
## syslogd config: one file in several rules
ns '
printf "kern.* shared\nmail.* shared\nuser.* out4\n" > c4
"$BB_LINKS"/syslogd -n -f c4 -O out4 & p=$!
up
send "<1>k" "<17>m" "<9>u"
sync out4
stop $p
for f in shared out4; do echo "--- $f"; sed -E "s/^[A-Z][a-z]{2} [ 0-9][0-9] [0-9:]{8} [^ ]+ //" $f | sort; done
'
## syslogd config: messages matching no rule go to the default file
ns '
printf "kern.* k.log\n" > c5
"$BB_LINKS"/syslogd -n -f c5 -O out5 & p=$!
up
send "<1>user.alert" "<0>kern.emerg"
sync out5
stop $p
for f in k.log out5; do echo "--- $f"; sed -E "s/^[A-Z][a-z]{2} [ 0-9][0-9] [0-9:]{8} [^ ]+ //" $f 2>&1 | grep -v "SYNC\|syslogd"; done
'
## syslogd -R sends to a remote host by UDP [timeout=30]
NETNS=1 ns '
python3 -c "
import socket,time
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.bind((\"127.0.0.1\",5514)); s.settimeout(0.1)
t=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); t.bind((\"127.0.0.1\",514)); t.settimeout(0.01)
end=time.time()+3
while time.time()<end:
    for x in (s,t):
        try: print(x.getsockname()[1], repr(x.recv(1000)), flush=True)
        except socket.timeout: pass
" > rcv.out &
sleep 0.5
"$BB_LINKS"/syslogd -n -R 127.0.0.1:5514 -O loc1 & p=$!
up
send "<14>to remote" "plain" "<13>dup" "<13>dup"
sleep 0.5
stop $p
ls loc1 2>&1 | head -1
rm /var/run/syslogd.pid
"$BB_LINKS"/syslogd -n -R 127.0.0.1:5514 -R 127.0.0.1 -L -O loc2 & p=$!
up
send "<14>both"
sync loc2
stop $p
ts < loc2 | cut -d" " -f3- | grep -v SYNC
wait
sort rcv.out | grep -v SYNCMARK
'
## syslogd -R with bad addresses [timeout=30]
NETNS=1 ns '
for a in nonexistent.invalid "[::1" "[::1]x" "1.2.3.4:99999" "1.2.3.4:" "1.2.3.4:x"; do
  echo "== $a"
  "$BB_LINKS"/syslogd -n -R "$a" -O out & p=$!
  up
  send "<14>msg"
  sleep 0.3
  stop $p
  rm /var/run/syslogd.pid
done
'
## syslogd TERM removes the pidfile and the -C shared buffer
ns '
"$BB_LINKS"/syslogd -n -C & p=$!
up
bb logger hello
sleep 0.3
bb logread | cut -d" " -f3-
wc -l < /proc/sysvipc/shm; wc -l < /proc/sysvipc/sem
kill -TERM $p; wait $p; echo rc=$?
ls /var/run | wc -l
wc -l < /proc/sysvipc/shm; wc -l < /proc/sysvipc/sem
bb logread; echo rc=$?
'
## syslogd dies of the signals it does not catch, leaving its pidfile
ns '
"$BB_LINKS"/syslogd -n -O out & p=$!
up
kill -USR1 $p; wait $p; echo rc=$?
ls /var/run
rm -f /var/run/syslogd.pid
"$BB_LINKS"/syslogd -n -O out2 & p=$!
up
kill -ALRM $p; wait $p; echo rc=$?
ts < out | cut -d" " -f3-
'
## syslogd INT while messages keep coming [timeout=20]
ns '
"$BB_LINKS"/syslogd -n -O out & p=$!
up
( for i in $(seq 300); do bb logger -t flood "m $i"; done ) 2>/dev/null &
sleep 0.3
kill -INT $p; wait $p; echo rc=$?
wait
ls /var/run | wc -l
tail -1 out | cut -d" " -f3-
'
