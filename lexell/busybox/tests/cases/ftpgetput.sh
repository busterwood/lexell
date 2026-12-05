## ftpget downloads a file [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?; cat small; cat ftp.log
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget with local and remote names [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget 127.0.0.1 mine small; echo rc=$?; cat mine; ls
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget a large file [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget 127.0.0.1 big; echo rc=$?; cmp big srv/big && echo same
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget an empty file [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget 127.0.0.1 empty; echo rc=$?; wc -c < empty
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget to stdout with - [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget 127.0.0.1 - small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget -v reports commands [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget -v 127.0.0.1 small 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget -vv [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget -vv 127.0.0.1 small 2>&1 | head -3
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget -u and -p are sent [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget -u bob -p secret 127.0.0.1 small; echo rc=$?; cat ftp.log
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget --username and --password long options [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget --username bob --password secret 127.0.0.1 small; echo rc=$?; cat ftp.log
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget default user and password [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget 127.0.0.1 small; grep -E 'USER|PASS' ftp.log
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget -P port [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 2121 normal & waitfor ready.2121
bb ftpget -P 2121 127.0.0.1 small; echo rc=$?; cat small
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget --port port [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 2121 normal & waitfor ready.2121
bb ftpget --port 2121 127.0.0.1 small; echo rc=$?; cat small
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget -P with a bad service name [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
bb ftpget -P nosuchsvc 127.0.0.1 small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget -c continues a partial file [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
head -c 4 srv/small > small; bb ftpget -c 127.0.0.1 small; echo rc=$?; cat small; grep REST ftp.log
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget --continue [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
head -c 4 srv/small > small; bb ftpget --continue 127.0.0.1 small; echo rc=$?; cat small
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget -c with an empty local file downloads whole [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
: > small; bb ftpget -c 127.0.0.1 small; echo rc=$?; cat small; grep -c REST ftp.log
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget -c with no local file dies in stat [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget -c 127.0.0.1 small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget -c when the server refuses REST [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 norest & waitfor ready.21
echo xx > small; bb ftpget -c 127.0.0.1 small; echo rc=$?; cat small
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget without SIZE support [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 nosize & waitfor ready.21
bb ftpget -c 127.0.0.1 small; echo rc=$?; cat small
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget uses PASV when EPSV is refused [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 pasv & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?; cat small; grep -E 'EPSV|PASV' ftp.log
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget bad PASV answer [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 pasvbad & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget PASV port out of range [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 pasvbig & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget PASV answer without a closing parenthesis [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 pasvnoparen & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?; cat small
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget PASV not implemented [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 nopasv & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget no such remote file [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget 127.0.0.1 nosuch; echo rc=$?; ls
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget RETR refused [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 badretr & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?; ls
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget final 226 missing [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 bad226 & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget login refused at USER [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 baduser & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget login refused at PASS [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 badpass & waitfor ready.21
bb ftpget -u x -p y 127.0.0.1 small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget server needs no password [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 nopass & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?; grep -c PASS ftp.log
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget greeting is not 220 [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
python3 ftp.srv.py 21 badgreet & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget multi-line greeting [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 multigreet & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?; cat small
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget server closes the connection at once [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
python3 ftp.srv.py 21 eof & waitfor ready.21
bb ftpget 127.0.0.1 small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget connection refused [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
bb ftpget 127.0.0.1 small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget bad host [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
bb ftpget 'no such host' small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget too few arguments [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
bb ftpget 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget too many arguments [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
bb ftpget 127.0.0.1 a b c; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget --help [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
bb ftpget --help; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpget local file not writable [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpget 127.0.0.1 /nonexistent/dir/f small; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput uploads a file [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
seq 1 5000 > up; bb ftpput 127.0.0.1 up; echo rc=$?; cmp up srv/up && echo same; cat ftp.log
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput remote name and local name [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
seq 1 100 > up; bb ftpput 127.0.0.1 remote up; echo rc=$?; cmp up srv/remote && echo same
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput from stdin with - [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
seq 1 100 | bb ftpput 127.0.0.1 remote -; echo rc=$?; wc -l < srv/remote
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput empty file [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
: > up; bb ftpput 127.0.0.1 up; echo rc=$?; wc -c < srv/up
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput large file [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
seq 1 200000 > up; bb ftpput 127.0.0.1 up; echo rc=$?; cmp up srv/up && echo same
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput -v [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
echo x > up; bb ftpput -v 127.0.0.1 up 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput -u -p -P [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 2121 normal & waitfor ready.2121
echo x > up; bb ftpput -u bob -p pw -P 2121 127.0.0.1 up; echo rc=$?; cat ftp.log
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput uses PASV when EPSV is refused [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 pasv & waitfor ready.21
echo x > up; bb ftpput 127.0.0.1 up; echo rc=$?; cat srv/up
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput STOR answer 125 is accepted [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 stor125 & waitfor ready.21
echo x > up; bb ftpput 127.0.0.1 up; echo rc=$?; cat srv/up
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput STOR refused [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 badstor & waitfor ready.21
echo x > up; bb ftpput 127.0.0.1 up; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput missing local file [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
bb ftpput 127.0.0.1 remote nosuchfile; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput -c is accepted [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 normal & waitfor ready.21
echo x > up; bb ftpput -c 127.0.0.1 up; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput too few arguments [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
bb ftpput 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpput login refused [timeout=20]
cat > ftp.srv.py <<'EOF_ftp_srv_py'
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

port = int(sys.argv[1]); mode = sys.argv[2] if len(sys.argv) > 2 else 'normal'
s = listen(port)
log = open('ftp.log', 'a', buffering=1)
os.makedirs('srv', exist_ok=True)
def reply(c, t): c.sendall(t.encode() + b'\r\n')
def line(f):
    l = f.readline()
    return l.decode(errors='replace').rstrip('\r\n') if l else None
c, _ = s.accept(); f = c.makefile('rb')
if mode == 'noreply': time.sleep(20); sys.exit()
if mode == 'badgreet': reply(c, '421 go away'); sys.exit()
if mode == 'eof': c.close(); sys.exit()
if mode == 'multigreet': c.sendall(b'220-welcome\r\n  more text\r\n220 ready\r\n')
else: reply(c, '220 ftp ready')
data = None; rest = 0; ds = None
while True:
    l = line(f)
    if l is None: break
    log.write(l + '\n')
    cmd, _, arg = l.partition(' ')
    cmd = cmd.upper()
    if cmd == 'USER':
        if mode == 'baduser': reply(c, '530 no such user')
        elif mode == 'nopass' : reply(c, '230 logged in')
        else: reply(c, '331 password please')
    elif cmd == 'PASS':
        if mode == 'badpass': reply(c, '530 login incorrect')
        else: reply(c, '230 welcome')
    elif cmd == 'TYPE': reply(c, '200 type set')
    elif cmd == 'EPSV':
        if mode in ('pasv', 'pasvbad', 'pasvnoparen', 'pasvbig'): reply(c, '500 no epsv'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        reply(c, '229 Entering Extended Passive Mode (|||%d|)' % ds.getsockname()[1])
    elif cmd == 'PASV':
        if mode == 'nopasv': reply(c, '502 not implemented'); continue
        ds = socket.socket(); ds.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ds.bind(('127.0.0.1', 0)); ds.listen(1)
        p = ds.getsockname()[1]
        if mode == 'pasvbad': reply(c, '227 Entering Passive Mode garbage')
        elif mode == 'pasvbig': reply(c, '227 Entering Passive Mode (127,0,0,1,300,5)')
        elif mode == 'pasvnoparen': reply(c, '227 Entering Passive Mode 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        else: reply(c, '227 Entering Passive Mode (127,0,0,1,%d,%d)' % (p >> 8, p & 255))
    elif cmd == 'SIZE':
        pth = 'srv/' + arg
        if mode != 'nosize' and os.path.exists(pth): reply(c, '213 %d' % os.path.getsize(pth))
        else: reply(c, '550 no size')
    elif cmd == 'REST':
        rest = int(arg); reply(c, '350 restarting' if mode != 'norest' else '502 no rest')
    elif cmd == 'RETR':
        pth = 'srv/' + arg
        if not os.path.exists(pth): reply(c, '550 no such file'); continue
        if mode == 'badretr': reply(c, '451 local error'); continue
        reply(c, '150 opening')
        d, _ = ds.accept()
        with open(pth, 'rb') as fh:
            fh.seek(rest if mode != 'norest' else 0); d.sendall(fh.read())
        d.close(); rest = 0
        reply(c, '226 done' if mode != 'bad226' else '426 aborted')
    elif cmd == 'STOR':
        if mode == 'badstor': reply(c, '553 not allowed'); continue
        reply(c, '150 ok' if mode != 'stor125' else '125 ok')
        d, _ = ds.accept()
        out = b''
        while True:
            b = d.recv(65536)
            if not b: break
            out += b
        d.close()
        open('srv/' + arg.replace('/', '_'), 'wb').write(out)
        reply(c, '226 stored')
    elif cmd == 'QUIT': reply(c, '221 bye'); break
    else: reply(c, '500 unknown')
c.close()
EOF_ftp_srv_py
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
mkdir -p srv; printf 'hello ftp\n' > srv/small; seq 1 20000 > srv/big; : > srv/empty
python3 ftp.srv.py 21 baduser & waitfor ready.21
echo x > up; bb ftpput 127.0.0.1 up; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
