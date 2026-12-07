## tftp progress bar on a terminal
$ cat > srv.py <<'EOF'
$ import socket, struct, os, sys, signal
$ signal.alarm(25)
$ s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(('127.0.0.1', 69)); open('ready', 'w').close()
$ d, a = s.recvfrom(2048)
$ parts = d[2:].split(b'\0')
$ data = open(parts[0].decode(), 'rb').read()
$ opts = {parts[i].decode().lower(): parts[i+1] for i in range(2, len(parts) - 1, 2)}
$ t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
$ bs = 512
$ if 'tsize' in opts:
$     t.sendto(struct.pack('>H', 6) + b'tsize\0' + str(len(data)).encode() + b'\0', a)
$     t.recvfrom(2048)
$ blk = 1; pos = 0
$ while True:
$     chunk = data[pos:pos+bs]
$     t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
$     t.recvfrom(2048)
$     blk += 1; pos += bs
$     if len(chunk) < bs: break
$ EOF
$ seq 1 20000 > big
run unshare -rn bash -c 'ip link set lo up; python3 srv.py & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/tftp" -g -r big -l got 127.0.0.1; echo rc=$?; ls'
wait
sleep 0.3
snap
## tftp progress bar on a narrow terminal [size=50x10]
$ cat > srv.py <<'EOF'
$ import socket, struct, os, sys, signal
$ signal.alarm(25)
$ s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(('127.0.0.1', 69)); open('ready', 'w').close()
$ d, a = s.recvfrom(2048)
$ parts = d[2:].split(b'\0')
$ data = open(parts[0].decode(), 'rb').read()
$ opts = {parts[i].decode().lower(): parts[i+1] for i in range(2, len(parts) - 1, 2)}
$ t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
$ bs = 512
$ if 'tsize' in opts:
$     t.sendto(struct.pack('>H', 6) + b'tsize\0' + str(len(data)).encode() + b'\0', a)
$     t.recvfrom(2048)
$ blk = 1; pos = 0
$ while True:
$     chunk = data[pos:pos+bs]
$     t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
$     t.recvfrom(2048)
$     blk += 1; pos += bs
$     if len(chunk) < bs: break
$ EOF
$ seq 1 20000 > big
run unshare -rn bash -c 'ip link set lo up; python3 srv.py & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/tftp" -g -r big -l got 127.0.0.1; echo rc=$?; ls'
wait
sleep 0.3
snap
## tftp download to a terminal stdout
$ cat > srv.py <<'EOF'
$ import socket, struct, os, sys, signal
$ signal.alarm(25)
$ s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(('127.0.0.1', 69)); open('ready', 'w').close()
$ d, a = s.recvfrom(2048)
$ parts = d[2:].split(b'\0')
$ data = open(parts[0].decode(), 'rb').read()
$ opts = {parts[i].decode().lower(): parts[i+1] for i in range(2, len(parts) - 1, 2)}
$ t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
$ bs = 512
$ if 'tsize' in opts:
$     t.sendto(struct.pack('>H', 6) + b'tsize\0' + str(len(data)).encode() + b'\0', a)
$     t.recvfrom(2048)
$ blk = 1; pos = 0
$ while True:
$     chunk = data[pos:pos+bs]
$     t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
$     t.recvfrom(2048)
$     blk += 1; pos += bs
$     if len(chunk) < bs: break
$ EOF
$ seq 1 20000 > big
run unshare -rn bash -c 'ip link set lo up; python3 srv.py & while [ ! -e ready ]; do sleep 0.05; done; "$BB_LINKS/tftp" -g -r big -l - 127.0.0.1 > out; wc -c < out; echo rc=$?; ls'
wait
sleep 0.3
snap
