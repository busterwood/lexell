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
## logread without syslogd -C
ns '
bb logread; echo rc=$?
bb logread -f; echo rc=$?
bb logread -F; echo rc=$?
'
## logread shows the messages syslogd -C kept
ns '
"$BB_LINKS"/syslogd -n -C & p=$!
up
bb logger hello
bb logger -p daemon.err -t tg two
bb logger -p mail.crit three
sleep 0.3
bb logread | ts; echo rc=$?
bb logread | ts | wc -l
stop $p
bb logread; echo rc=$?
'
## logread -F dumps and follows [timeout=30]
ns '
"$BB_LINKS"/syslogd -n -C & p=$!
up
bb logger one
sleep 0.2
(timeout 2 $BB_LINKS/logread -F | ts > f.out; echo "rc=${PIPESTATUS[0]}" >> f.out) &
sleep 0.7
bb logger two
sleep 1.8
cat f.out | cut -d" " -f3-
stop $p
'
## logread -f only shows new messages [timeout=30]
ns '
"$BB_LINKS"/syslogd -n -C & p=$!
up
bb logger old
sleep 0.2
(timeout 2 $BB_LINKS/logread -f | ts > f.out) &
sleep 0.7
bb logger new
sleep 1.8
cut -d" " -f3- f.out
stop $p
'
## logread with a small circular buffer that wraps
ns '
"$BB_LINKS"/syslogd -n -C4 & p=$!
up
for i in $(seq 1 60); do bb logger -t w "message number $i $(head -c $((i*3)) /dev/zero | tr "\0" q)"; done
sleep 0.3
bb logread | ts | md5sum
bb logread | ts | cut -c1-50 | head -3
bb logread | wc -l
stop $p
'
## logread with messages longer than the buffer share
ns '
"$BB_LINKS"/syslogd -n -C4 & p=$!
up
for i in 1 2 3; do bb logger -t big "$(head -c 250 /dev/zero | tr "\0" z)"; done
python3 -c "
import socket
s=socket.socket(socket.AF_UNIX,socket.SOCK_DGRAM); s.connect(\"/dev/log\")
for i in range(30): s.send(b\"<14>\"+bytes([65+i%26])*200)
"
sleep 0.3
bb logread | ts | cut -c1-40 | sort | uniq -c | sort -rn | head -3
bb logread | wc -c
stop $p
'
## logread with an empty buffer
ns '
"$BB_LINKS"/syslogd -n -C -l 1 & p=$!
up
timeout 3 $BB_LINKS/logread; echo rc=$?
timeout 2 $BB_LINKS/logread -F; echo rc=$?
stop $p
'
## logread shows -C size in kilobytes
ns '
"$BB_LINKS"/syslogd -n -C8 & p=$!
up
for i in $(seq 1 30); do bb logger -t sz "$(head -c 300 /dev/zero | tr "\0" y)"; done
sleep 0.3
bb logread | wc -c
stop $p
'
## logread option errors
ns '
bb logread -x 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
bb logread --help 2>&1 | head -7
'
## logread -f dies of the fatal signals [timeout=30]
ns '
"$BB_LINKS"/syslogd -n -C & p=$!
up
bb logger one
for s in HUP INT TERM USR1 QUIT; do
  "$BB_LINKS"/logread -f > f.$s & q=$!
  sleep 0.3
  kill -$s $q; wait $q; echo "$s rc=$?"
  cut -d" " -f3- f.$s
done
stop $p
'
## logread -f into a closed pipe dies of SIGPIPE [timeout=30]
ns '
"$BB_LINKS"/syslogd -n -C & p=$!
up
bb logger one
( bb logread -f | head -c 3; echo; echo "rc=${PIPESTATUS[0]}" > rc ) &
sleep 0.5
bb logger two
bb logger three
sleep 1.5
bb logger four
for i in $(seq 60); do [ -s rc ] && break; sleep 0.1; done
cat rc
stop $p
'
