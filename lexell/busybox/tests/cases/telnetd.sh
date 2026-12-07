## telnetd usage [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
bb telnetd -z 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd bad port [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
bb telnetd -F -p abc 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd port out of range [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
bb telnetd -F -p 70000 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -w with -i [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
bb telnetd -w 1 -i 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd bad bind address [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
bb telnetd -F -p 2323 -b 999.1.1.1 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd port in use [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
python3 -c "import socket,time;s=socket.socket();s.bind(('127.0.0.1',2323));s.listen(1);time.sleep(3)" & sleep 0.5; bb telnetd -F -p 2323 -b 127.0.0.1 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd greeting and issue [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo ready
EOF_L
printf 'Welcome to %%n\\r\n\\s \\m \\r|\\q|\\l|%%l|%%x|\\\\|\\\n' > issue
srv -l ./login.sh -f issue
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.waiteof()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd issue escapes [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo ready
EOF_L
printf '\\S|\\s|\\n|\\h|\\m|\\l|%%d|%%t|\\D|\\o|\\O|\\v|\\r|\\u\n' > issue
sed -i 's/|\\v|/|/; s/|\\r|/|/' issue
srv -l ./login.sh -f issue
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd issue file with a trailing backslash [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo ready
EOF_L
printf 'abc\\' > issue
srv -l ./login.sh -f issue
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd issue file with blank lines [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo ready
EOF_L
printf '\n\nline\n\n' > issue
srv -l ./login.sh -f issue
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd missing issue file [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo ready
EOF_L
srv -l ./login.sh -f /nonexistent/issue
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd shell output and exit [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo hello
echo world
exit 3
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
print(c.waiteof())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd input is echoed and read [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read a
echo got:$a
read b
echo got:$b
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.say('first\r\n')
c.say('second\r\n')
print(c.waiteof())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd cr lf and cr nul are one cr [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
head -c 8 | od -An -tx1
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.say(b'a\r\nb\r\x00c\r\n')
c.say(b'zz')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd cr at the end of a packet then lf [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
head -c 4 | od -An -tx1
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'a\r'); time.sleep(0.3); c.tx(b'\nb\r'); time.sleep(0.3); c.tx(b'\x00c'); c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd iac iac is one 0xff [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
head -c 3 | od -An -tx1
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.say(b'x\xff\xffy')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd telnet commands are dropped [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
head -c 4 | od -An -tx1
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'\xff\xfb\x01a\xff\xfd\x03b\xff\xf1c\xff\xfc\x18d')
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd iac sb other than naws [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
head -c 5 | od -An -tx1
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'a\xff\xfa\x18\x00xterm\xff\xf0b')
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd nops and ayt [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
head -c 3 | od -An -tx1
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.say(b'a\xff\xf6b\xff\xf1c')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd ayt is answered with iac nop [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
sleep 2
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.say(b'\xff\xf6')
c.say(b'\xff\xf6\xff\xf6')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd all two byte commands [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
head -c 2 | od -An -tx1
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
for i in range(240, 250): c.tx(bytes([255, i]))
c.say(b'ab')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd window size [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read x
stty size
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'\xff\xfa\x1f\x00\x50\x00\x18\xff\xf0')
c.say(b'\r\n')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd window size big [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read x
stty size
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'\xff\xfa\x1f\x01\x2c\x01\x90\xff\xf0')
c.say(b'\r\n')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd window size with an escaped 255 [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read x
stty size
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'\xff\xfa\x1f\x00\xff\xff\x00\x18\xff\xf0')
c.say(b'\r\n')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd window size with four escaped bytes [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read x
stty size
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'\xff\xfa\x1f\xff\xff\xff\xff\xff\xff\xff\xff\xff\xf0')
c.say(b'\r\n')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd window size row escaped [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read x
stty size
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'\xff\xfa\x1f\x00\x50\x00\xff\xff\xff\xf0')
c.say(b'\r\n')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd window size zero is ignored [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read x
stty size
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'\xff\xfa\x1f\x00\x00\x00\x18\xff\xf0')
c.say(b'\r\n')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd window size twice [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read x
stty size
read y
stty size
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'\xff\xfa\x1f\x00\x50\x00\x18\xff\xf0')
c.say(b'\r\n')
c.tx(b'\xff\xfa\x1f\x00\x20\x00\x10\xff\xf0')
c.say(b'\r\n')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd window size split in many packets [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read x
stty size
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
for b in [b'\xff', b'\xfa', b'\x1f', b'\x00', b'\x50', b'\x00', b'\x18', b'\xff', b'\xf0']:
    c.tx(b); time.sleep(0.15)
c.say(b'\r\n')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd window size followed by data in one packet [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read x
stty size
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.say(b'\xff\xfa\x1f\x00\x50\x00\x18\xff\xf0\r\n')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd window size logged with -v [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read x
stty size
EOF_L
srv -l ./login.sh -f /dev/null -v
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'\xff\xfa\x1f\x00\x50\x00\x18\xff\xf0')
c.say(b'\r\n')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd incomplete iac at end of stream [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
head -c 1 | od -An -tx1; cat >/dev/null; echo eof
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'a\xff')
c.s.shutdown(socket.SHUT_WR)
c.show(1.0)
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd incomplete naws at end of stream [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
head -c 1 | od -An -tx1; cat >/dev/null; echo eof
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'a\xff\xfa\x1f\x00')
c.s.shutdown(socket.SHUT_WR)
c.show(1.0)
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd 0xff in the output is doubled [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
printf 'a\377b\377\377c\n'
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd output newline becomes crlf [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
printf 'a\nb\n\n'
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd tabs are expanded [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
printf 'a\tb\n'
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd big output [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
seq 1 200000
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
b = b''
while True:
    d = c.rd(1.0)
    b += d
    if not d or c.closed: break
b = b.replace(b'<EOF>', b'')
print(len(b), hashlib.md5(b).hexdigest())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd big input [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
head -c 300000 | md5sum
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
d = bytes((i * 7 + 3) % 251 for i in range(300000))
d = d.replace(b'\xff', b'\xfe')
c.tx(d)
print(hashlib.md5(d).hexdigest())
c.show(1.5)
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd big input with iacs [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
head -c 100000 | md5sum
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
import random
random.seed(5)
out = b''; exp = b''
while len(exp) < 100000:
    k = random.randint(0, 6)
    if k == 0: out += b'\xff\xff'; exp += b'\xff'
    elif k == 1: out += b'\xff\xfb\x01'
    elif k == 2: out += b'\xff\xf1'
    elif k == 3: out += b'\xff\xfa\x1f\x00\x50\x00\x18\xff\xf0'
    else:
        x = bytes(random.choice([65,66,67,68,69]) for i in range(random.randint(1, 40))); out += x; exp += x
exp = exp[:100000]
print(len(exp))
c.tx(out)
c.s.shutdown(socket.SHUT_WR)
c.show(1.5)
print(hashlib.md5(exp).hexdigest())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd client eof gives eof on the pty [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
cat >/dev/null
echo done > ../done.txt
sleep 1
EOF_L
mkdir w; cd w
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx('some\r\n')
c.s.shutdown(socket.SHUT_WR)
c.show(1.5)
EOF_P
cd ..
cat done.txt
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd client close ends the session [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
trap 'echo hup > ../hup.txt' HUP
cat >/dev/null
echo eof > ../eof.txt
EOF_L
mkdir w; cd w
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.s.close()
time.sleep(1.0)
EOF_P
sleep 0.3
cd ..
cat eof.txt hup.txt 2>&1
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd session without icanon gets no eof from a close [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty raw -echo
head -c 100 >/dev/null
echo eof > ../e2.txt
EOF_L
mkdir w; cd w
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.s.close()
time.sleep(1.0)
EOF_P
cd ..
cat e2.txt 2>&1
ls e2.txt 2>&1stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd the connection closes when the shell exits [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo bye
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
t0 = time.time()
print(c.waiteof(5), time.time() - t0 < 2.0)
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd background process keeps the pty open [timeout=30]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
sleep 3 &
echo bye
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
t0 = time.time()
print(c.waiteof(10), 2.0 < time.time() - t0 < 6.0)
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -K closes when the shell exits [timeout=30]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
sleep 4 &
echo bye
EOF_L
srv -l ./login.sh -f /dev/null -K
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
t0 = time.time()
print(c.waiteof(10), time.time() - t0 < 2.5)
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -K with a long running shell [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo start
read x
echo end
EOF_L
srv -l ./login.sh -f /dev/null -K
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.say('go\r\n')
print(c.waiteof(5))
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -K flushes the output before closing [timeout=30]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
seq 1 20000
sleep 5 &
exit 0
EOF_L
srv -l ./login.sh -f /dev/null -K
python3 -  <<'EOF_P'
from tc import *
c = TC()
b = b''
while True:
    d = c.rd(0.8)
    b += d
    if c.closed or not d: break
b = b.replace(b'<EOF>', b'')
print(len(b), hashlib.md5(b).hexdigest(), c.closed)
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd missing login program [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
srv -l /nonexistent/login -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
print(c.waiteof(5))
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd login program that is not executable [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
echo x > nx; srv -l ./nx -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
print(c.waiteof(5))
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd login in the path [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo path-ok
EOF_L
export PATH=$PWD:$PATH
srv -l login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd the shell is a session leader on a tty [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
tty | sed 's/[0-9]*$/N/'
awk '{print ($1==$6), ($1==$5), ($1==$8), ($7 != -1)}' /proc/$$/stat
[ -t 0 ] && [ -t 1 ] && [ -t 2 ] && echo ttys
echo "$0" "$#"
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd terminal modes [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
stty -a | tr ';' '\n' | grep -v 'rows\|speed\|line =' | tr -s ' \n' ' ' | fold -w 100
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd file descriptors in the session [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
ls /proc/$$/fd | tr '\n' ' '; echo
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd environment is passed on [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo "[$FOO]"
EOF_L
export FOO=bar
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd sessions in parallel [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read x
echo id:$x
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
a = TC(); b = TC()
a.show(); b.show()
b.say('two\r\n')
a.say('one\r\n')
print(a.waiteof(), b.waiteof())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd sessions one after another [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo hi
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
for i in range(3):
    c = TC()
    c.show()
    c.waiteof()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd many sessions [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
sleep 3
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
cs = [TC() for i in range(12)]
for c in cs: c.rd(0.3)
print(len(cs))
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd client closes while the shell floods [timeout=30]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
seq 1 1000000
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.rd(0.3)
c.s.close()
time.sleep(0.5)
d = TC()
d.show()
d.s.close()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd client resets while the shell floods [timeout=30]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
seq 1 1000000
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.rd(0.3)
import struct
c.s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack('ii', 1, 0))
c.s.close()
time.sleep(0.5)
d = TC()
d.rd(0.3)
print('alive')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd the server survives a client that sends garbage [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo ok
EOF_L
srv -l ./login.sh -f /dev/null
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(os.urandom(5000))
time.sleep(0.3)
d = TC()
d.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -b binds to an address [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo ok
EOF_L
srv -l ./login.sh -f /dev/null -b 127.0.0.1
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
try:
    TC(host='127.0.0.2')
except OSError as e: print('refused', e.errno)
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -b with another loopback address [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo ok
EOF_L
srv -l ./login.sh -f /dev/null -b 127.0.0.2
python3 -  <<'EOF_P'
from tc import *
c = TC(host='127.0.0.2')
c.show()
try:
    TC()
except OSError as e: print('refused', e.errno)
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -p other port [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'E'
#!/bin/sh
echo ok
E
bb telnetd -F -p 4242 -l ./login.sh -f /dev/null & SP=$!; waitlisten 4242
python3 -  <<'EOF_P'
from tc import *
c = TC(4242)
c.show()
EOF_P
kill $SP
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd listens on ipv6 with -b ::1 [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo ok
EOF_L
srv -l ./login.sh -f /dev/null -b ::1
python3 -  <<'EOF_P'
from tc import *
c = TC(host='::1')
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd sigterm [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
srv -l ./nx
kill -TERM $SP; { wait $SP; } 2>/dev/null; echo rc=$?
SP=
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -S in the foreground [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
echo ok
EOF_L
srv -l ./login.sh -f /dev/null -S -v
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -vv [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'EOF_L'
#!/bin/sh
read x
stty size
EOF_L
srv -l ./login.sh -f /dev/null -vv
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'\xff\xfa\x1f\x00\x50\x00\x18\xff\xf0')
c.say(b'\r\n')
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd daemonizes without -F [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'E'
#!/bin/sh
echo ok
E
bb telnetd -p 2323 -l ./login.sh -f /dev/null; echo rc=$?
waitlisten 2323
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
kill $(ss -ltnp | grep ':2323 ' | sed -E 's/.*pid=([0-9]+).*/\1/')
sleep 0.2
ss -ltn | grep -c ':2323 '
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -i under tcpsvd [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'E'
#!/bin/sh
read x
echo got:$x
E
bb tcpsvd 127.0.0.1 2323 $BB_LINKS/telnetd -i -l ./login.sh -f /dev/null 2>/dev/null & SP=$!; waitlisten 2323
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.say('abc\r\n')
print(c.waiteof(5))
EOF_P
kill $SP
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -i window size and exit [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'E'
#!/bin/sh
read x
stty size
E
bb tcpsvd 127.0.0.1 2323 $BB_LINKS/telnetd -i -l ./login.sh -f /dev/null 2>/dev/null & SP=$!; waitlisten 2323
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.tx(b'\xff\xfa\x1f\x00\x30\x00\x0c\xff\xf0')
c.say('\r\n')
print(c.waiteof(5))
EOF_P
kill $SP
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -i with issue [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'E'
#!/bin/sh
echo ok
E
printf 'issue \\s\n' > issue
bb tcpsvd 127.0.0.1 2323 $BB_LINKS/telnetd -i -l ./login.sh -f issue 2>/dev/null & SP=$!; waitlisten 2323
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
kill $SP
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -i with a flood [timeout=30]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'E'
#!/bin/sh
stty raw -echo
seq 1 100000
E
bb tcpsvd 127.0.0.1 2323 $BB_LINKS/telnetd -i -l ./login.sh -f /dev/null 2>/dev/null & SP=$!; waitlisten 2323
python3 -  <<'EOF_P'
from tc import *
c = TC()
b = b''
while True:
    d = c.rd(1.0)
    b += d
    if not d or c.closed: break
b = b.replace(b'<EOF>', b'')
print(len(b), hashlib.md5(b).hexdigest())
EOF_P
kill $SP
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -i with stdin closed by the client [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
mk <<'E'
#!/bin/sh
cat >/dev/null
echo eof >&2
E
bb tcpsvd 127.0.0.1 2323 $BB_LINKS/telnetd -i -l ./login.sh -f /dev/null 2>/dev/null & SP=$!; waitlisten 2323
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.s.shutdown(socket.SHUT_WR)
print(c.waiteof(5))
EOF_P
kill $SP
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -w exits when idle [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
cat > wl.py <<'EOF_W'
import socket, os, sys
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 2323)); s.listen(5)
os.dup2(s.fileno(), 0)
if s.fileno() != 0: s.close()
os.execv(sys.argv[1], sys.argv[1:])
EOF_W
mk <<'E'
#!/bin/sh
echo ok
E
s=$(date +%s)
python3 wl.py $BB_LINKS/telnetd -w 2 -l ./login.sh -f /dev/null
echo rc=$?
e=$(date +%s)
[ $((e-s)) -ge 2 ] && [ $((e-s)) -le 4 ] && echo timing-ok || echo timing-bad $((e-s))
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -w serves a client then exits [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
cat > wl.py <<'EOF_W'
import socket, os, sys
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 2323)); s.listen(5)
os.dup2(s.fileno(), 0)
if s.fileno() != 0: s.close()
os.execv(sys.argv[1], sys.argv[1:])
EOF_W
mk <<'E'
#!/bin/sh
read x
echo got:$x
E
(python3 wl.py $BB_LINKS/telnetd -w 2 -l ./login.sh -f /dev/null; echo rc=$? > w.rc) & W=$!
waitlisten 2323
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
c.say('hey\r\n')
print(c.waiteof(5))
EOF_P
wait $W; cat w.rc
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -w with two clients [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
cat > wl.py <<'EOF_W'
import socket, os, sys
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 2323)); s.listen(5)
os.dup2(s.fileno(), 0)
if s.fileno() != 0: s.close()
os.execv(sys.argv[1], sys.argv[1:])
EOF_W
mk <<'E'
#!/bin/sh
read x
echo got:$x
E
(python3 wl.py $BB_LINKS/telnetd -w 3 -l ./login.sh -f /dev/null; echo rc=$? > w.rc) & W=$!
waitlisten 2323
python3 -  <<'EOF_P'
from tc import *
a = TC(); b = TC()
a.show(); b.show()
b.say('b\r\n'); a.say('a\r\n')
print(a.waiteof(5), b.waiteof(5))
EOF_P
wait $W; cat w.rc
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -w does not exit while a session is open [timeout=30]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
cat > wl.py <<'EOF_W'
import socket, os, sys
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 2323)); s.listen(5)
os.dup2(s.fileno(), 0)
if s.fileno() != 0: s.close()
os.execv(sys.argv[1], sys.argv[1:])
EOF_W
mk <<'E'
#!/bin/sh
read x
echo got:$x
E
(python3 wl.py $BB_LINKS/telnetd -w 1 -l ./login.sh -f /dev/null; echo rc=$? > w.rc) & W=$!
waitlisten 2323
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
time.sleep(2.5)
c.say('late\r\n')
print(c.waiteof(5))
EOF_P
wait $W; cat w.rc
EOF_INNER
unshare -rn bash t_inner.sh
## telnetd -w huge timeout is capped [timeout=20]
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
cat > tc.py <<'EOF_TC'

import socket, sys, re, time, os, hashlib
def esc(b):
    b = re.sub(rb'/dev/pts/\d+', b'/dev/pts/N', b)
    b = re.sub(rb'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*, \d\d [A-Z][a-z]+ \d{4}', b'DATE', b)
    b = re.sub(rb'\b\d\d:\d\d:\d\d\b', b'HH:MM:SS', b)
    return repr(b)
class TC:
    def __init__(s, port=2323, host='127.0.0.1'):
        s.s = socket.create_connection((host, port)); s.s.settimeout(0.3)
        s.closed = False
    def rd(s, quiet=0.6, limit=20.0):
        b = b''; last = time.time(); start = last
        while time.time() - start < limit:
            try:
                d = s.s.recv(65536)
                if not d: s.closed = True; b += b'<EOF>'; break
                b += d; last = time.time()
            except socket.timeout:
                if time.time() - last >= quiet: break
            except ConnectionError: s.closed = True; b += b'<RST>'; break
        return b
    def show(s, quiet=0.6): b = s.rd(quiet); print(esc(b)); return b
    def tx(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def say(s, b, quiet=0.6): s.tx(b); return s.show(quiet)
    def waiteof(s, limit=10):
        t0 = time.time()
        while time.time() - t0 < limit:
            b = s.rd(0.2)
            if s.closed: return True
        return False
EOF_TC
export PYTHONPATH=$PWD

srv() { bb telnetd -F -p 2323 "$@" 2>err.txt & SP=$!; waitlisten 2323; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; sed -E 's/pfd:[0-9]+/pfd:N/' err.txt; rm -f err.txt; }
mk() { cat > login.sh; chmod +x login.sh; }
cat > wl.py <<'EOF_W'
import socket, os, sys
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 2323)); s.listen(5)
os.dup2(s.fileno(), 0)
if s.fileno() != 0: s.close()
os.execv(sys.argv[1], sys.argv[1:])
EOF_W
mk <<'E'
#!/bin/sh
echo ok
E
(python3 wl.py $BB_LINKS/telnetd -w 99999999999 -l ./login.sh -f /dev/null; echo rc=$? > w.rc) & W=$!
waitlisten 2323
python3 -  <<'EOF_P'
from tc import *
c = TC()
c.show()
EOF_P
kill %1 2>/dev/null; kill $(ss -ltnp | grep ':2323 ' | sed -E 's/.*pid=([0-9]+).*/\1/') 2>/dev/null; wait $W; true
EOF_INNER
unshare -rn bash t_inner.sh
