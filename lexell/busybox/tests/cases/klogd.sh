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
## klogd reports that it cannot read the kernel log
ns '
rcv 1 got.txt
bb klogd -n; echo rc=$?
wait
ts < got.txt
'
## klogd -c sets the console level (silently refused)
ns '
rcv 1 got.txt
bb klogd -c 3 -n; echo rc=$?
bb klogd -n -c 8; echo rc=$?
wait
ts < got.txt | cut -d" " -f2-
'
## klogd option errors
ns '
bb klogd -n -c 9; echo rc=$?
bb klogd -n -c 0; echo rc=$?
bb klogd -n -c x; echo rc=$?
bb klogd -x 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
bb klogd -n extra; echo rc=$?
bb klogd --help 2>&1 | head -9
'
## klogd runs as a daemon unless -n
ns '
rcv 2 got.txt
bb klogd; echo rc=$?
sleep 1
wait
ts < got.txt | cut -d" " -f2-
ls /var/run | wc -l
'
## klogd does not write a pidfile that outlives it
ns '
rcv 1 got.txt
bb klogd -n
wait
ls /var/run | wc -l
'
