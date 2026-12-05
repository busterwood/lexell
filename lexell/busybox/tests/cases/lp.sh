## lpr sends a file [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello world\n' > f.txt
python3 srv.py ok & waitfor ready
bb lpr -P lp@127.0.0.1 f.txt; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr reads stdin [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
python3 srv.py ok & waitfor ready
printf 'from stdin\n' | bb lpr -P lp@127.0.0.1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr -V is verbose [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py ok & waitfor ready
bb lpr -V -P lp@127.0.0.1 f.txt 2>&1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr -h -m -C -J [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py ok & waitfor ready
bb lpr -h -m -C class1 -J 'my job' -P lp@127.0.0.1 f.txt; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr -U user [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py ok & waitfor ready
bb lpr -U someone -P lp@127.0.0.1 f.txt; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr uses PRINTER [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py ok & waitfor ready
PRINTER=myq@127.0.0.1 bb lpr f.txt; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr -P queue only connects to localhost [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py ok & waitfor ready
bb lpr -P myq f.txt; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr -P host:port [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
LPPORT=1515 python3 srv.py ok & waitfor ready
bb lpr -P lp@127.0.0.1:1515 f.txt; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr an empty file [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
> f.txt
python3 srv.py ok & waitfor ready
bb lpr -P lp@127.0.0.1 f.txt 2>&1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr a missing file [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
python3 srv.py ok & waitfor ready
bb lpr -P lp@127.0.0.1 nosuch.txt 2>&1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr two files [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'a\n' > a.txt; printf 'b\n' > b.txt
python3 srv.py ok & waitfor ready
bb lpr -P lp@127.0.0.1 a.txt b.txt 2>&1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr a big file [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
head -c 300000 /dev/zero | tr '\0' 'x' > f.txt
python3 srv.py ok & waitfor ready
bb lpr -P lp@127.0.0.1 f.txt; echo rc=$?; wait
cat srv.log | norm
echo; wc -c f.txt
EOF_INNER
unshare -rn bash t_inner.sh
## lpr the server refuses the queue [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py refuse1 & waitfor ready
bb lpr -P lp@127.0.0.1 f.txt 2>&1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr the server refuses the control file [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py refuse2 & waitfor ready
bb lpr -P lp@127.0.0.1 f.txt 2>&1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr the server refuses the data file [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py refuse4 & waitfor ready
bb lpr -P lp@127.0.0.1 f.txt 2>&1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr a long error message [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py long & waitfor ready
bb lpr -P lp@127.0.0.1 f.txt 2>&1 | head -c 400; echo rc=$?; wait
EOF_INNER
unshare -rn bash t_inner.sh
## lpr the server closes at once [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py close & waitfor ready
bb lpr -P lp@127.0.0.1 f.txt 2>&1; echo rc=$?; wait
EOF_INNER
unshare -rn bash t_inner.sh
## lpr nothing is listening [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
bb lpr -P lp@127.0.0.1 f.txt 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## lpr unknown host [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
bb lpr -P lp@nosuch.invalid f.txt 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## lpr unknown option [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
bb lpr -z 2>&1 | head -3
EOF_INNER
unshare -rn bash t_inner.sh
## lpr a queue name with an at sign twice [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py ok & waitfor ready
bb lpr -P a@127.0.0.1@b f.txt 2>&1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr long fields are truncated [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py ok & waitfor ready
bb lpr -C $(printf 'c%.0s' $(seq 50)) -J $(printf 'j%.0s' $(seq 120)) -U $(printf 'u%.0s' $(seq 50)) -h -m -P lp@127.0.0.1 f.txt; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpr control characters of one char lines are removed [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
printf 'hello\n' > f.txt
python3 srv.py ok & waitfor ready
bb lpr -C x -J y -P lp@127.0.0.1 f.txt; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpq shows the queue [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
python3 srv.py lpq & waitfor ready
bb lpq -P lp@127.0.0.1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpq -s short format [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
python3 srv.py lpq & waitfor ready
bb lpq -s -P lp@127.0.0.1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpq -f forces printing [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
python3 srv.py lpq & waitfor ready
bb lpq -f -P lp@127.0.0.1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpq -d deletes jobs [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
python3 srv.py lprm & waitfor ready
bb lpq -d -P lp@127.0.0.1 12 34 56; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpq -d with no jobs [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
python3 srv.py lprm & waitfor ready
bb lpq -d -P lp@127.0.0.1; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpq -U user [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
python3 srv.py lprm & waitfor ready
bb lpq -U bob -d -P lp@127.0.0.1 7; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpq -s -d -f together [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
python3 srv.py lpq & waitfor ready
bb lpq -s -d -f -P lp@127.0.0.1 7; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpq uses PRINTER [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
python3 srv.py lpq & waitfor ready
PRINTER=zz@127.0.0.1 bb lpq; echo rc=$?; wait
cat srv.log | norm
EOF_INNER
unshare -rn bash t_inner.sh
## lpq nothing is listening [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
bb lpq -P lp@127.0.0.1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## lpq -V is not an option [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
bb lpq -V 2>&1 | head -3
EOF_INNER
unshare -rn bash t_inner.sh
## lpd receives a job in spooling mode [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd())
cf = b'Hhost\nPuser\n'
s.sendall(b'\x02%d cfA001host\n' % len(cf)); print(rd()); s.sendall(cf + b'\0'); print(rd())
data = b'print me\n'
s.sendall(b'\x03%d dfA001host\n' % len(data)); print(rd()); s.sendall(data + b'\0'); print(rd())
s.close()
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd with a helper program [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd())
cf = b'Hhost\nPuser\n'
s.sendall(b'\x02%d cfA001host\n' % len(cf)); print(rd()); s.sendall(cf + b'\0'); print(rd())
data = b'print me\n'
s.sendall(b'\x03%d dfA001host\n' % len(data)); print(rd()); s.sendall(data + b'\0'); print(rd())
s.close()
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool sh -c 'env | grep -E "^(DATAFILE|H|P)=" | sort > env.out; cat "$DATAFILE" >> env.out' 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd with a helper program: files after [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd())
cf = b'Hhost\nPuser\n'
s.sendall(b'\x02%d cfA001host\n' % len(cf)); print(rd()); s.sendall(cf + b'\0'); print(rd())
data = b'print me\n'
s.sendall(b'\x03%d dfA001host\n' % len(data)); print(rd()); s.sendall(data + b'\0'); print(rd())
s.close()
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool sh -c 'ls; true' 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd unknown command [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x01lp\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd empty command [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd empty queue [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd queue with only bad characters [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02../..\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd queue name is sanitised [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02l.p/\n'); print(rd()); s.sendall(b'\x03 x\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd non-spooling queue is a file [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02out\n'); print(rd()); s.sendall(b'\x03 5 dfAx\n'); print(rd()); s.sendall(b'hello\0'); print(rd()); s.close()
EOF_C
touch spool/out
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd non-spooling queue ignores the control file [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02out\n'); print(rd()); s.sendall(b'\x02 5 cfAx\n'); print(rd()); s.sendall(b'hello\0'); print(rd()); s.sendall(b'\x03 3 dfAx\n'); print(rd()); s.sendall(b'abc\0'); print(rd()); s.close()
EOF_C
touch spool/out
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd duplicated subcommand [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x02 3 cfA\n'); print(rd()); s.sendall(b'abc\0'); print(rd()); s.sendall(b'\x02 3 cfB\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd no file name [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x0212\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd bad length [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x02xx cfA\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd negative length [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x02-1 cfA\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd huge length [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x024294967295 cfA\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd control file too big [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x0216385 cfA\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd data file may be big [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x03200000 dfA\n'); print(rd()); s.sendall(b'x' * 200000 + b'\0'); print(rd()); s.close()
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd short data [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x03100 dfA\n'); print(rd()); s.sendall(b'short'); time.sleep(0.2); s.shutdown(socket.SHUT_WR); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd missing terminating zero [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x033 dfA\n'); print(rd()); s.sendall(b'abcX'); time.sleep(0.2); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd only the control file arrives with a helper [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x023 cfA\n'); print(rd()); s.sendall(b'abc\0'); print(rd()); s.close()
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool true 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd file names are sanitised [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x023 ../c.f/A\n'); print(rd()); s.sendall(b'abc\0'); print(rd()); s.close()
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd the same file name twice [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x023 cfA\n'); print(rd()); s.sendall(b'abc\0'); print(rd()); s.sendall(b'\x033 cfA\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd an existing file name [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x023 cfA\n'); print(rd())
EOF_C
touch spool/lp/cfA
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd the spool directory is missing [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd nosuchspool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd without arguments uses the current directory [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd()); s.sendall(b'\x023 cfA\n'); print(rd()); s.sendall(b'abc\0'); print(rd()); s.close()
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd  2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd peer closes at once [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.close()
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd a very long command line [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02' + b'q' * 6000 + b'\n'); print(rd())
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
## lpd helper receives the control file variables [timeout=20]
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
[ -z "$IN_UTS" ] && { export IN_UTS=1; exec unshare -u bash t_inner.sh; }
hostname testhost
cat > srv.py <<'EOF_S'
import socket, sys, os, time
mode = sys.argv[1]
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', int(os.environ.get('LPPORT', '515')))); s.listen(4)
open('ready', 'w').close()
c, _ = s.accept()
import re
class NL:
    def __init__(s): s.f = open('srv.log', 'wb')
    def write(s, b): s.f.write(re.sub(rb'fA\d{3}', b'fANNN', b))
    def close(s): s.f.close()
log = NL()
def rd_line():
    b = b''
    while not b.endswith(b'\n'):
        d = c.recv(1)
        if not d: return b
        b += d
    return b
def rd_n(n):
    b = b''
    while len(b) < n:
        d = c.recv(n - len(b))
        if not d: break
        b += d
    return b
def ack(): c.sendall(b'\0')
if mode in ('ok', 'refuse1', 'refuse2', 'refuse3', 'refuse4', 'refuse5', 'long'):
    n = 0
    l = rd_line(); log.write(b'CMD %r\n' % l); n += 1
    if mode == 'refuse1': c.sendall(b'no such queue\n'); sys.exit()
    if mode == 'long': c.sendall(b'x' * 300); sys.exit()
    ack()
    while True:
        l = rd_line()
        if not l: break
        log.write(b'CMD %r\n' % l)
        n += 1
        if mode == 'refuse2' and n == 2: c.sendall(b'bad control\n'); break
        ack()
        size = int(l[1:].split(b' ')[0])
        data = rd_n(size + 1)
        log.write(b'DATA %r\n' % data)
        if mode == 'refuse3' and l[0] == 3 - 1 + 1 and l[:1] == b'\x02': pass
        if mode == 'refuse4' and l[:1] == b'\x03': c.sendall(b'printer on fire'); break
        ack()
elif mode == 'lpq':
    l = rd_line(); log.write(b'CMD %r\n' % l)
    c.sendall(b'queue status\nline two\n')
elif mode == 'lprm':
    l = rd_line(); log.write(b'CMD %r\n' % l)
elif mode == 'close':
    pass
log.close()
EOF_S
norm() { sed -E 's/fA[0-9]{3}/fANNN/g'; }
mkdir -p spool/lp
cat > cl.py <<'EOF_C'
import socket, sys, time
s = socket.create_connection(('127.0.0.1', 515)); s.settimeout(5)
def rd():
    try: return s.recv(1000)
    except Exception as e: return b'<%s>' % type(e).__name__.encode()
s.sendall(b'\x02lp\n'); print(rd())
cf = b'Hhost\nPuser\nCclass\nJjob\nLL\nMmail\nldfA001host\n'
s.sendall(b'\x02%d cfA001host\n' % len(cf)); print(rd()); s.sendall(cf + b'\0'); print(rd())
data = b'print me\n'
s.sendall(b'\x03%d dfA001host\n' % len(data)); print(rd()); s.sendall(data + b'\0'); print(rd())
s.close()
EOF_C
bb tcpsvd -E 127.0.0.1 515 $BB_LINKS/lpd spool sh -c 'env | grep -E "^[A-Za-z]=" | sort > env.out; true' 2>/dev/null & SP=$!
waitlisten 515
python3 cl.py; echo; sleep 0.3; kill $SP; wait $SP 2>/dev/null; (cd spool; find . -type f | sort | while read f; do echo "$f $(stat -c %a $f) $(od -An -c < $f | head -3)"; done); true
EOF_INNER
unshare -rn bash t_inner.sh
