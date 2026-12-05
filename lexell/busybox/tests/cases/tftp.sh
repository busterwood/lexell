## tftp -g downloads a file [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -g -r small 127.0.0.1; echo rc=$?; cat small; cat srv.log
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -g -l local name [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -g -r small -l mine 127.0.0.1; echo rc=$?; cat mine; ls
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -g remote path gives basename [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
mkdir srv/d; echo deep > srv/d/f; bb tftp -g -r d/f 127.0.0.1; echo rc=$?; cat f
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -g to stdout with -l - [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -g -r small -l - 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -g large file many blocks [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -g -r big 127.0.0.1 2>err; echo rc=$?; cmp big srv/big && echo same; cat err | tr '\r' '\n' | tail -2
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -g empty file [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -g -r empty 127.0.0.1 2>/dev/null; echo rc=$?; wc -c < empty
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -g size exactly one block [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -g -r exact512 127.0.0.1 2>/dev/null; echo rc=$?; wc -c < exact512
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -g -b blocksize negotiated [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -g -b 1024 -r exact1024 127.0.0.1 2>/dev/null; echo rc=$?; wc -c < exact1024; cat srv.log
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -g -b with a server that ignores options [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 noopts  & waitudp 69
bb tftp -g -b 1024 -r big 127.0.0.1 2>err; echo rc=$?; cmp big srv/big && echo same; grep -v '%' err | head -3
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -b too small [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb tftp -g -b 62 -r x 127.0.0.1; echo rc=$?; bb tftp -g -b 63 -r x 127.0.0.1 2>&1 | head -2 | cut -c1-40; echo
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -b too large and not a number [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb tftp -g -b 65465 -r x 127.0.0.1; echo rc=$?; bb tftp -g -b abc -r x 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp server demands a bad block size [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 badblk  & waitudp 69
bb tftp -g -b 1024 -r small 127.0.0.1; echo rc=$?; ls
EOF_INNER
unshare -rn bash t_inner.sh
## tftp file not found on the server [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -g -r nosuch 127.0.0.1; echo rc=$?; ls
EOF_INNER
unshare -rn bash t_inner.sh
## tftp server errors with codes [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 error 2 & waitudp 69
bb tftp -g -r x 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp server error with a message [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 error 0 "something broke" & waitudp 69
bb tftp -g -r x 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp server error 9 unknown code [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 error 9 & waitudp 69
bb tftp -g -r x 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -p uploads a file [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
seq 1 2000 > up; bb tftp -p -l up -r up 127.0.0.1 2>/dev/null; echo rc=$?; cmp up srv/up.up && echo same; cat srv.log
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -p reads stdin without -l [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
seq 1 100 | bb tftp -p -r fromstdin 127.0.0.1 2>/dev/null; echo rc=$?; cat srv/up.fromstdin | wc -l
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -p with -b [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
seq 1 5000 > up; bb tftp -p -b 2048 -l up -r up 127.0.0.1 2>/dev/null; echo rc=$?; cmp up srv/up.up && echo same; cat srv.log
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -p exact multiple of the block size [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
head -c 1024 /dev/zero > up; bb tftp -p -l up -r up 127.0.0.1 2>/dev/null; echo rc=$?; wc -c < srv/up.up
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -p refused by the server [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 wrqerr  & waitudp 69
echo x > up; bb tftp -p -l up -r up 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp -p local file missing [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -p -l nosuch -r up 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp with a port argument [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 6969 normal  & waitudp 6969
bb tftp -g -r small 127.0.0.1 6969; echo rc=$?; cat small
EOF_INNER
unshare -rn bash t_inner.sh
## tftp with a service name port [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -g -r small 127.0.0.1 tftp 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp hpa compat: -c get [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp 127.0.0.1 -m binary -c get small; echo rc=$?; cat small
EOF_INNER
unshare -rn bash t_inner.sh
## tftp hpa compat: -c put [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
echo up > f; bb tftp 127.0.0.1 -c put f 2>/dev/null; echo rc=$?; cat srv/up.f
EOF_INNER
unshare -rn bash t_inner.sh
## tftp hpa compat: -lc get [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -lc get small 127.0.0.1; echo rc=$?; cat small
EOF_INNER
unshare -rn bash t_inner.sh
## tftp no get or put is usage [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb tftp -r x 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp both get and put is usage [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb tftp -g -p -r x 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp no host is usage [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb tftp -g -r x; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp no file is usage [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb tftp -g 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp bad host [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb tftp -g -r x 'no such host'; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp bad port [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb tftp -g -r x 127.0.0.1 nosuchport; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp --help [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb tftp --help; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp write failure to an unwritable local file [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -g -r small -l /nonexistent/dir/f 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp no server answers: times out [timeout=60]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb tftp -g -r small 127.0.0.1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftp progress bar on stderr [timeout=20]
cat > tftp.srv.py <<'EOF_tftp_srv_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port, proto=socket.SOCK_DGRAM)
log = open('srv.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def err(sock, a, code, msg): sock.sendto(struct.pack('>HH', 5, code) + msg.encode() + b'\0', a)
n = 0
while True:
    d, a = s.recvfrom(2048)
    op = struct.unpack('>H', d[:2])[0]
    parts = d[2:].split(b'\0')
    fname = parts[0].decode(); md = parts[1].decode(); opts = {}
    for i in range(2, len(parts) - 1, 2): opts[parts[i].decode().lower()] = parts[i+1].decode()
    log.write('%s %s %s %s\n' % ('RRQ' if op == 1 else 'WRQ', fname, md, sorted(opts.items())))
    t = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); t.bind(('127.0.0.1', 0)); t.settimeout(3)
    if mode == 'silent': continue
    if mode == 'error': err(t, a, int(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else ''); continue
    bs = 512; oack = b''
    if mode != 'noopts':
        if 'blksize' in opts:
            bs = int(opts['blksize']);
            if mode == 'badblk': bs = 99999999
            oack += b'blksize\0' + str(bs).encode() + b'\0'
        if 'tsize' in opts and op == 1:
            path = 'srv/' + fname
            sz = os.path.getsize(path) if os.path.exists(path) else 0
            oack += b'tsize\0' + str(sz).encode() + b'\0'
    if op == 1:
        path = 'srv/' + fname
        if not os.path.exists(path): err(t, a, 1, 'File not found'); continue
        data = open(path, 'rb').read()
        blk = 1
        if oack:
            t.sendto(struct.pack('>H', 6) + oack, a)
            r, _ = t.recvfrom(2048)
            if mode == 'badblk': continue
        pos = 0
        while True:
            chunk = data[pos:pos+bs]
            for tries in range(5):
                t.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                try:
                    r, _ = t.recvfrom(2048)
                except socket.timeout:
                    continue
                if struct.unpack('>HH', r[:4]) == (4, blk): break
            pos += bs; blk += 1
            if len(chunk) < bs: break
    else:
        path = 'srv/up.' + fname.replace('/', '_')
        if mode == 'wrqerr': err(t, a, 2, 'no way'); continue
        if oack: t.sendto(struct.pack('>H', 6) + oack, a); 
        else: t.sendto(struct.pack('>HH', 4, 0), a)
        out = b''; blk = 1
        while True:
            r, _ = t.recvfrom(2048)
            o, b = struct.unpack('>HH', r[:4])
            if o == 3 and b == blk:
                out += r[4:]
                t.sendto(struct.pack('>HH', 4, b), a)
                blk += 1
                if len(r) - 4 < bs: break
        open(path, 'wb').write(out)
EOF_tftp_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mkdir -p srv; printf 'hello tftp\n' > srv/small; seq 1 5000 > srv/big; : > srv/empty; head -c 512 /dev/zero > srv/exact512; head -c 1024 /dev/zero > srv/exact1024
python3 tftp.srv.py 69 normal  & waitudp 69
bb tftp -g -r big 127.0.0.1 2>err >/dev/null; echo rc=$?; cat err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd serves a file [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get small; wait; cat dl.out; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd serves a large file [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get big; wait; cmp dl.out srv/big && echo same; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd serves an empty file [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get empty; wait; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd missing file [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get nosuch; wait; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd blksize and tsize options [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get big blksize 1024 tsize 0; wait; cmp dl.out srv/big && echo same; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd tsize only [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get small tsize 0; wait; cat dl.out
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd bad blksize [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get small blksize 10; wait; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd absolute path stays inside the directory [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get /small; wait; cat dl.out
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd refuses dot in file name [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get ../small; wait; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd refuses dot in a subdirectory name [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
mkdir srv/d; echo x > srv/d/.hid; python3 cli.py 6969 get d/.hid; wait; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd mode must be octet [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get small mode=netascii; wait; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd mode octet in any case [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get small mode=OcTeT; wait; cat dl.out
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd upload to an existing file [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
echo old > srv/target; seq 1 1000 > up.in; python3 cli.py 6969 put target; wait; cmp srv/target up.in && echo same; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd upload to a missing file without -c fails [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv 2>tftpd.err & waitfor ready.6969
seq 1 10 > up.in; python3 cli.py 6969 put newfile; wait; ls srv; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd -c allows creation [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 -c srv 2>tftpd.err & waitfor ready.6969
seq 1 1000 > up.in; python3 cli.py 6969 put newfile; wait; cmp srv/newfile up.in && echo same; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd -r prohibits upload [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 -r srv 2>tftpd.err & waitfor ready.6969
echo old > srv/target; seq 1 10 > up.in; python3 cli.py 6969 put target; wait; cat srv/target; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd -r still serves downloads [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 -r srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get small; wait; cat dl.out
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd upload with blksize [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 -c srv 2>tftpd.err & waitfor ready.6969
seq 1 3000 > up.in; python3 cli.py 6969 put newfile blksize 1024; wait; cmp srv/newfile up.in && echo same
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd -u unknown user [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 -u nosuchuser srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get small; wait; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd -l silences messages [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 -l srv 2>tftpd.err & waitfor ready.6969
python3 cli.py 6969 get nosuch; wait; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd without a socket is usage [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
bb tftpd </dev/null; echo rc=$?; bb tftpd --help; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## tftpd chroot directory failing falls back to chdir [timeout=20]
cat > cli.py <<'EOF_cli_py'
import socket, sys, os, threading, time, signal
signal.alarm(25)
def listen(port, host='127.0.0.1', proto=socket.SOCK_STREAM):
    s = socket.socket(socket.AF_INET if ':' not in host else socket.AF_INET6, proto)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((host, port))
    if proto == socket.SOCK_STREAM: s.listen(16)
    open('ready.%d' % port, 'w').close()
    return s
def readline(c):
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: break
        b += d
    return b

import struct
port = int(sys.argv[1]); op = sys.argv[2]; fname = sys.argv[3]; extra = sys.argv[4:]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(3)
opts = b''.join(e.encode() + b'\0' for e in extra if not e.startswith('mode='))
mode = [e[5:] for e in extra if e.startswith('mode=')]
mode = (mode[0] if mode else 'octet').encode()
pkt = struct.pack('>H', 1 if op == 'get' else 2) + fname.encode() + b'\0' + mode + b'\0' + opts
s.sendto(pkt, ('127.0.0.1', port))
data = b''
try:
    if op == 'get':
        blk = 1
        while True:
            r, a = s.recvfrom(70000)
            o = struct.unpack('>H', r[:2])[0]
            if o == 5:
                print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode()); break
            if o == 6:
                print('OACK', r[2:].replace(b'\0', b'|').decode()); s.sendto(struct.pack('>HH', 4, 0), a); continue
            b = struct.unpack('>H', r[2:4])[0]
            data += r[4:]
            s.sendto(struct.pack('>HH', 4, b), a)
            if len(r) - 4 < (int(extra[1]) if extra and extra[0] == 'blksize' else 512): break
        open('dl.out', 'wb').write(data)
        print('got', len(data))
    else:
        payload = open('up.in', 'rb').read()
        r, a = s.recvfrom(70000)
        o = struct.unpack('>H', r[:2])[0]
        if o == 5:
            print('ERROR', struct.unpack('>H', r[2:4])[0], r[4:-1].decode())
        else:
            if o == 6: print('OACK', r[2:].replace(b'\0', b'|').decode())
            bs = int(extra[1]) if extra and extra[0] == 'blksize' else 512
            blk = 1; pos = 0
            while True:
                chunk = payload[pos:pos+bs]
                s.sendto(struct.pack('>HH', 3, blk) + chunk, a)
                r, _ = s.recvfrom(2048)
                assert struct.unpack('>HH', r[:4]) == (4, blk)
                blk += 1; pos += bs
                if len(chunk) < bs: break
            print('sent', len(payload))
except socket.timeout:
    print('timeout')
EOF_cli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > runtftpd.py <<'EOF2'
import socket, os, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', int(sys.argv[1])))
open('ready.%s' % sys.argv[1], 'w').close()
os.dup2(s.fileno(), 0)
os.execv(os.environ['BB_LINKS'] + '/tftpd', ['tftpd'] + sys.argv[2:])
EOF2
mkdir -p srv; printf 'hello tftpd\n' > srv/small; seq 1 3000 > srv/big; : > srv/empty
python3 runtftpd.py 6969 srv/nonexistent 2>tftpd.err & waitfor ready.6969
wait; cat tftpd.err
EOF_INNER
unshare -rn bash t_inner.sh
