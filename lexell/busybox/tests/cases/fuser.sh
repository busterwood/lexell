## fuser finds the process that has a file open
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
bb fuser f; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser on a file nobody has open
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
bb fuser f; echo "rc=$?"
EOS
## fuser -s prints nothing but the status
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
bb fuser -s f; echo "rc=$?"
bb fuser -s /etc/hostname; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser lists several processes
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 100 < f & q=$!; sleep 100 > f & r=$!; sleep 0.2
bb fuser f; echo "rc=$?"
kill $p $q $r; wait 2>/dev/null
EOS
## fuser several files
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f; echo y > g
sleep 100 < f & p=$!; sleep 100 < g & q=$!; sleep 0.2
bb fuser f g; echo "rc=$?"
bb fuser g; echo "rc=$?"
kill $p $q; wait 2>/dev/null
EOS
## fuser file named twice
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
bb fuser f f; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser sees the current directory of a process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
mkdir d
(cd d; exec sleep 100) & p=$!; sleep 0.2
bb fuser d; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser sees the executable of a process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
cp "$(command -v sleep)" ./mysleep
./mysleep 100 & p=$!; sleep 0.2
bb fuser mysleep; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser sees a mapped library
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
bb fuser /usr/lib/libc.so.6 > $O; echo "rc=$?"; grep -c . $O
rm -f $O
EOS
## fuser -m finds processes using the same filesystem
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
bb fuser -m f; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser -m -s
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb fuser -m -s /; echo "rc=$?"
EOS
## fuser -ms is the same as -m -s
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb fuser -ms /; echo "rc=$?"
EOS
## fuser -k kills the process
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
exec 2>/dev/null
bb fuser -k f; echo "rc=$?"
sleep 0.2; kill -0 $p 2>/dev/null; echo "alive=$?"
{ wait $p; } 2>/dev/null; echo "wait=$?"
EOS
## fuser -k -s kills quietly
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
exec 2>/dev/null
bb fuser -ks f; echo "rc=$?"
sleep 0.2; { wait $p; } 2>/dev/null; echo "wait=$?"
EOS
## fuser -TERM kills with SIGTERM
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
exec 2>/dev/null
bb fuser -TERM -k f; echo "rc=$?"
{ wait $p; } 2>/dev/null; echo "wait=$?"
EOS
## fuser -HUP with the signal after the option
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
exec 2>/dev/null
bb fuser -k -HUP f; echo "rc=$?"
{ wait $p; } 2>/dev/null; echo "wait=$?"
EOS
## fuser -15 kills with SIGTERM
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
exec 2>/dev/null
bb fuser -15 -k f; echo "rc=$?"
{ wait $p; } 2>/dev/null; echo "wait=$?"
EOS
## fuser -SIGUSR1 kills with SIGUSR1
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
exec 2>/dev/null
bb fuser -SIGUSR1 -k f; echo "rc=$?"
{ wait $p; } 2>/dev/null; echo "wait=$?"
EOS
## fuser -k ignores a process that traps the signal
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
(trap '' TERM; exec sleep 100 < f) & p=$!; sleep 0.3
exec 2>/dev/null
bb fuser -TERM -k f; echo "rc=$?"
sleep 0.2; kill -0 $p; echo "alive=$?"
kill -9 $p; wait 2>/dev/null
EOS
## fuser without -k does not kill
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
exec 2>/dev/null
bb fuser -TERM f; echo "rc=$?"
sleep 0.2; kill -0 $p; echo "alive=$?"
kill $p; wait 2>/dev/null
EOS
## fuser -- ends the signal search
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
bb fuser -- f; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser a file whose name starts with a dash
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > ./-f
sleep 100 < ./-f & p=$!; sleep 0.2
bb fuser -- -f; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser missing file
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb fuser nosuchfile; echo "rc=$?"
EOS
## fuser missing file among known ones
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
bb fuser f nosuchfile; echo "rc=$?"
EOS
## fuser no arguments
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb fuser 2>&1 | head -2; echo "rc=$?"
EOS
## fuser bad option
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb fuser -x f 2>&1 | tail -n +2 | head -3
EOS
## fuser options only
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
bb fuser -m 2>&1 | head -2
EOS
## fuser a directory
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
mkdir d
(cd d; exec sleep 100) & p=$!; sleep 0.2
bb fuser -m d; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser a symbolic link follows the link
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f; ln -s f l
sleep 100 < f & p=$!; sleep 0.2
bb fuser l; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser a file opened through a link
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f; ln -s f l
sleep 100 < l & p=$!; sleep 0.2
bb fuser f; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser a hard link
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f; ln f h
sleep 100 < h & p=$!; sleep 0.2
bb fuser f; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser a deleted file still open
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
echo x > f
sleep 100 < f & p=$!; sleep 0.2
rm f; ls | wc -l
bb fuser /proc/$p/fd/0; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser a fifo
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
mkfifo ff
sleep 100 <> ff & p=$!; sleep 0.2
bb fuser ff; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser a character device
export -f bb
unshare -rpf --mount-proc bash <<'EOS'
O=$(mktemp)
sleep 100 < /dev/null & p=$!; sleep 0.2
bb fuser /dev/null > $O; echo "rc=$?"; grep -c . $O
kill $p; wait 2>/dev/null
rm -f $O
EOS
## fuser port on an unused tcp port
export -f bb
unshare -rpfn --mount-proc bash <<'EOS'
bb fuser 8080/tcp; echo "rc=$?"
EOS
## fuser tcp port with a listener
export -f bb
unshare -rpfn --mount-proc bash <<'EOS'
ip link set lo up
python3 -c 'import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", 8080)); s.listen(); time.sleep(100)' & p=$!; sleep 0.5
bb fuser 8080/tcp; echo "rc=$?"
bb fuser -4 8080/tcp; echo "rc=$?"
bb fuser -6 8080/tcp; echo "rc=$?"
bb fuser -s 8080/tcp; echo "rc=$?"
bb fuser 8081/tcp; echo "rc=$?"
bb fuser 8080/udp; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser tcp6 port
export -f bb
unshare -rpfn --mount-proc bash <<'EOS'
ip link set lo up
python3 -c 'import socket,time; s=socket.socket(socket.AF_INET6); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("::1", 8080)); s.listen(); time.sleep(100)' & p=$!; sleep 0.5
bb fuser 8080/tcp; echo "rc=$?"
bb fuser 8080/tcp6; echo "rc=$?"
bb fuser -4 8080/tcp6; echo "rc=$?"
bb fuser -6 8080/tcp6; echo "rc=$?"
bb fuser -6 8080/tcp; echo "rc=$?"
bb fuser -4 8080/tcp; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
## fuser udp port
export -f bb
unshare -rpfn --mount-proc bash <<'EOS'
ip link set lo up
python3 -c 'import socket,time; s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 5353)); time.sleep(100)' & p=$!; sleep 0.5
bb fuser 5353/udp; echo "rc=$?"
bb fuser 5353/tcp; echo "rc=$?"
exec 2>/dev/null
bb fuser -k -TERM 5353/udp; echo "rc=$?"
{ wait $p; } 2>/dev/null; echo "wait=$?"
EOS
## fuser port and a file together
export -f bb
unshare -rpfn --mount-proc bash <<'EOS'
ip link set lo up
echo x > f
python3 -c 'import socket,time; s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 5353)); time.sleep(100)' & p=$!
sleep 100 < f & q=$!; sleep 0.5
bb fuser 5353/udp f; echo "rc=$?"
kill $p $q; wait 2>/dev/null
EOS
## fuser 80/nosuchproto is a file name
export -f bb
unshare -rpfn --mount-proc bash <<'EOS'
bb fuser 80/nosuchproto; echo "rc=$?"
EOS
## fuser port with a signed number
export -f bb
unshare -rpfn --mount-proc bash <<'EOS'
bb fuser -- -1/tcp; echo "rc=$?"
EOS
## fuser a socket seen through its inode
export -f bb
unshare -rpfn --mount-proc bash <<'EOS'
ip link set lo up
python3 -c 'import socket,time; s=socket.socket(); s.bind(("127.0.0.1", 8080)); s.listen(); time.sleep(100)' & p=$!; sleep 0.5
bb fuser /proc/$p/fd/3; echo "rc=$?"
kill $p; wait 2>/dev/null
EOS
