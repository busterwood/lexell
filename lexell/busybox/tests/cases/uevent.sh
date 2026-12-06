# send netlink uevent messages (userspace-to-userspace works in a user+net
# namespace, where we have CAP_NET_ADMIN) to the uevent applet bound at pid
write_send() {
    cat > send.py <<'PY'
import socket, sys, time
pid = int(sys.argv[1])
s = socket.socket(socket.AF_NETLINK, socket.SOCK_DGRAM, 15)
s.bind((0, 0))
for f in sys.argv[2:]:
    s.sendto(open(f, 'rb').read(), (pid, 0))
    time.sleep(0.15)
PY
}
write_msgs() {
    python3 - <<'PY'
open('m1', 'wb').write(b"add@/dev/x\x00ACTION=add\x00DEVNAME=x\x00NOEQUALS\x00")
open('m2', 'wb').write(b"remove@/dev/x\x00ACTION=remove\x00DEVNAME=x\x00")
open('m3', 'wb').write(b"change@/dev/y\x00DEVNAME=y\x00")
open('mnonul', 'wb').write(b"add@/dev/z\x00ACTION=add\x00DEVNAME=z")
open('mempty', 'wb').write(b"add@/dev/e\x00\x00ACTION=add\x00")
open('mbig', 'wb').write(b"add@/dev/x\x00" + b"".join(b"V%d=v\x00" % i for i in range(130)) + b"ACTION=a\x00")
PY
}
write_send
write_msgs

## uevent --help
bb uevent --help; echo "rc=$?"
## uevent prints one netlink message (on a pty, so the lines are flush()ed)
cat > inner.sh <<'EOS'
"$BB_LINKS/uevent" &
p=$!
sleep 0.3
python3 send.py $p m1 2>/dev/null
sleep 0.3
kill $p
wait $p
echo rc=$?
EOS
unshare -rn script -q -c 'sh inner.sh' /dev/null
## uevent prints two messages, one per read
cat > inner.sh <<'EOS'
"$BB_LINKS/uevent" &
p=$!
sleep 0.3
python3 send.py $p m1 m2 2>/dev/null
sleep 0.3
kill $p
wait $p
echo rc=$?
EOS
unshare -rn script -q -c 'sh inner.sh' /dev/null
## uevent: a message without a final NUL
cat > inner.sh <<'EOS'
"$BB_LINKS/uevent" &
p=$!
sleep 0.3
python3 send.py $p mnonul 2>/dev/null
sleep 0.3
kill $p
wait $p
echo rc=$?
EOS
unshare -rn script -q -c 'sh inner.sh' /dev/null
## uevent: an empty string in the middle is a blank line
cat > inner.sh <<'EOS'
"$BB_LINKS/uevent" &
p=$!
sleep 0.3
python3 send.py $p mempty 2>/dev/null
sleep 0.3
kill $p
wait $p
echo rc=$?
EOS
unshare -rn script -q -c 'sh inner.sh' /dev/null
## uevent runs PROG with the event in its environment
cat > inner.sh <<'EOS'
"$BB_LINKS/uevent" /bin/sh -c 'echo "A=[$ACTION] D=[$DEVNAME] 1=[$1]"' sh arg1 &
p=$!
sleep 0.3
python3 send.py $p m1 m3 2>/dev/null
sleep 0.5
kill $p
wait $p
echo rc=$?
EOS
unshare -rn sh inner.sh
## uevent unsets the event variables after PROG
cat > inner.sh <<'EOS'
"$BB_LINKS/uevent" /bin/sh -c 'echo "A=[$ACTION] D=[$DEVNAME]"' &
p=$!
sleep 0.3
python3 send.py $p m1 m3 2>/dev/null
sleep 0.5
kill $p
wait $p
echo rc=$?
EOS
unshare -rn sh inner.sh
## uevent exports at most 127 NAME=VALUE strings
cat > inner.sh <<'EOS'
"$BB_LINKS/uevent" /bin/sh -c 'echo "[$V0][$V126][$V127][$V129][$ACTION]"' &
p=$!
sleep 0.3
python3 send.py $p mbig 2>/dev/null
sleep 0.5
kill $p
wait $p
echo rc=$?
EOS
unshare -rn sh inner.sh
## uevent: a value containing = is passed whole
cat > inner.sh <<'EOS'
"$BB_LINKS/uevent" /bin/sh -c 'echo "[$ACTION]"' &
p=$!
sleep 0.3
python3 - <<'PY'
open('meq', 'wb').write(b"add@/dev/x\x00ACTION=a=b=c\x00")
PY
python3 send.py $p meq 2>/dev/null
sleep 0.5
kill $p
wait $p
echo rc=$?
EOS
unshare -rn sh inner.sh
## uevent: a PROG that cannot be run is ignored
cat > inner.sh <<'EOS'
"$BB_LINKS/uevent" /nonexistent/prog &
p=$!
sleep 0.3
python3 send.py $p m1 2>/dev/null
sleep 0.3
kill $p
wait $p
echo rc=$?
EOS
unshare -rn sh inner.sh
## uevent blocks with no events
timeout 1 bb uevent; echo "rc=$?"
## uevent blocks with a PROG and no events
timeout 1 bb uevent /bin/echo RAN; echo "rc=$?"
## uevent blocks in a network namespace
unshare -rn timeout 1 sh -c '"$BB_LINKS/uevent"'; echo "rc=$?"
