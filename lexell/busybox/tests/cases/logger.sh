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
## logger sends a message
ns '
rcv 1 got.txt
bb logger hello world; echo rc=$?
wait
ts < got.txt
'
## logger joins its arguments with spaces
ns '
rcv 1 got.txt
bb logger a  b "c d" e
wait
ts < got.txt
'
## logger -t sets the tag
ns '
rcv 1 got.txt
bb logger -t mytag hello
bb logger -t "" empty
bb logger -t "a b" spaced
wait
ts < got.txt
'
## logger -p numeric priorities
ns '
rcv 1 got.txt
for p in 0 1 7 8 9 15 16 99 123 1000 7x; do bb logger -p $p "p=$p"; done
wait
ts < got.txt
'
## logger -p facility.level
ns '
rcv 1 got.txt
for p in user.notice daemon.err mail.crit kern.emerg local0.debug local7.warning authpriv.alert auth.info syslog.info news.panic uucp.error cron.warn lpr.err ftp.notice security.info mark.info; do bb logger -p $p "p=$p"; done
wait
ts < got.txt
'
## logger -p is case-insensitive
ns '
rcv 1 got.txt
bb logger -p LOCAL3.CRIT upper; bb logger -p Daemon.Err mixed
wait
ts < got.txt
'
## logger -p unknown names
ns '
bb logger -p foo.err x; echo rc=$?
bb logger -p user.foo x; echo rc=$?
bb logger -p foo x; echo rc=$?
bb logger -p . x; echo rc=$?
bb logger -p .err x; echo rc=$?
bb logger -p user. x; echo rc=$?
bb logger -p user.err.crit x; echo rc=$?
bb logger -p "" x; echo rc=$?
'
## logger -p with digits on both sides
ns '
rcv 1 got.txt
bb logger -p 3.4 a; bb logger -p 4.3 b; bb logger -p 200.200 c; bb logger -p 7x.3x d
wait
ts < got.txt
'
## logger -s also writes to standard error
ns '
rcv 1 got.txt
bb logger -s -t tg one two 2>err.txt; echo rc=$?
printf "l1\nl2\n" | bb logger -s -t tg 2>>err.txt
wait
ts < got.txt; cat err.txt
'
## logger reads standard input
ns '
rcv 1 got.txt
printf "first\nsecond\n\nthird" | bb logger -t in
wait
ts < got.txt
'
## logger skips empty lines and lone newlines
ns '
rcv 1 got.txt
printf "\n\nx\n\n" | bb logger
printf "" | bb logger
printf "\n" | bb logger
wait
ts < got.txt
'
## logger splits long input lines at 1023 bytes
ns '
rcv 1 got.txt
head -c 2500 /dev/zero | tr "\0" a | bb logger -t big
printf "%01022d\nshort\n" 0 | bb logger -t edge
printf "%01023d\nshort\n" 0 | bb logger -t edge2
wait
wc -c < got.txt; ts < got.txt | cut -c1-40
'
## logger arguments win over standard input
ns '
rcv 1 got.txt
echo from-stdin | bb logger -t t args here
wait
ts < got.txt
'
## logger message beginning with a dash
ns '
rcv 1 got.txt
bb logger -- -x -y
bb logger -t t -- --
wait
ts < got.txt
'
## logger with an empty message argument
ns '
rcv 1 got.txt
bb logger ""; bb logger "" ""
wait
ts < got.txt
'
## logger with non-ASCII and control characters
ns '
rcv 1 got.txt
bb logger "cafÃ© \ttab"
printf "bell\007 esc\033 ok\n" | bb logger
wait
ts < got.txt | cat -v
'
## logger stops a message at a NUL byte
ns '
rcv 1 got.txt
printf "ab\0cd\nef\n" | bb logger
wait
ts < got.txt
'
## logger without a listening syslogd is silent
ns '
bb logger nobody listens; echo rc=$?
echo x | bb logger -s -t t 2>&1; echo rc=$?
ls /dev/log 2>&1 | head -1
'
## logger tag defaults to the user name
ns '
rcv 1 got.txt
bb logger who
wait
ts < got.txt
id -un
'
## logger usage errors
ns '
bb logger -x 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
bb logger -p 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
bb logger -t 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
bb logger --help 2>&1 | head -8
'
## logger -p facility 0 and a priority-only value
ns '
rcv 1 got.txt
bb logger -p 0.3 kernfac; bb logger -p kern.info k2; bb logger -p 3 prionly; bb logger -p err prionly2
wait
ts < got.txt
'
## logger sends every message as its own datagram
ns '
rcv 1 got.txt
printf "a\nb\nc\n" | bb logger -t multi
bb logger -t multi one; bb logger -t multi two
wait
ts < got.txt | sort | uniq -c
'
