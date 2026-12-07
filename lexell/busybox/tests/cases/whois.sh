## whois plain query [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"Domain Name: EXAMPLE.COM\r\nRegistrar: X\r\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 example.com; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## whois query is logged with CRLF [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"Domain Name: EXAMPLE.COM\r\nRegistrar: X\r\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 example.com >/dev/null; od -c q.4343.log
EOF_INNER
unshare -rn bash t_inner.sh
## whois host:port in -h [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"Domain Name: EXAMPLE.COM\r\nRegistrar: X\r\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1:4343 example.com; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## whois retries with 'domain ' prefix [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    if q.startswith(b"domain "): return b"Domain: x\r\nanswer\r\n"
    return b"No match\r\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 example.com; echo rc=$?; cat q.4343.log
EOF_INNER
unshare -rn bash t_inner.sh
## whois never succeeds: prints the second reply [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"nothing here\r\n" if not q.startswith(b"domain ") else b"still nothing\r\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 example.com; echo rc=$?; cat q.4343.log
EOF_INNER
unshare -rn bash t_inner.sh
## whois empty reply [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b""
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 example.com; echo rc=$?; cat q.4343.log
EOF_INNER
unshare -rn bash t_inner.sh
## whois reply with bare LF and no final newline [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"Domain Name: A\nline two\nlast without newline"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 example.com | od -c
EOF_INNER
unshare -rn bash t_inner.sh
## whois reply with bare CR in the middle of a line [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"Domain Name: A\rhidden\nnext\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 example.com | od -c
EOF_INNER
unshare -rn bash t_inner.sh
## whois very long line is split at 2046 bytes [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"Domain Name: A\n" + b"x" * 5000 + b"\nend\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 example.com | awk '{print length($0)}'
EOF_INNER
unshare -rn bash t_inner.sh
## whois reply capped near 32k [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"Domain Name: A\n" + b"yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy\n" * 1000
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 example.com | wc -c
EOF_INNER
unshare -rn bash t_inner.sh
## whois domain: match is case-insensitive and trimmed [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"   DOMAIN:   Example\r\nfoo\r\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 example.com
EOF_INNER
unshare -rn bash t_inner.sh
## whois follows 'Whois Server:' redirect to port 43 [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"Domain Name: EXAMPLE.COM\r\n   Whois Server: 127.0.0.2\r\nother\r\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
cat > srv2.py <<'EOF_srv2_py'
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

def reply(q):
    return b"Domain: second\r\nfinal answer\r\n"
s = listen(43, '127.0.0.2')
log = open('q.43.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv2_py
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
python3 srv.py & waitfor ready.4343
python3 srv2.py & waitfor ready.43
bb whois -h 127.0.0.1 -p 4343 example.com; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## whois redirect with 'whois:' key [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"domain: example.com\r\nwhois:  127.0.0.2\r\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
cat > srv2.py <<'EOF_srv2_py'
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

def reply(q):
    return b"Domain: second\r\nfinal answer\r\n"
s = listen(43, '127.0.0.2')
log = open('q.43.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv2_py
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
python3 srv.py & waitfor ready.4343
python3 srv2.py & waitfor ready.43
bb whois -h 127.0.0.1 -p 4343 example.com
EOF_INNER
unshare -rn bash t_inner.sh
## whois -i shows the replies of every server [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"Domain Name: EXAMPLE.COM\r\nWhois Server: 127.0.0.2\r\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
cat > srv2.py <<'EOF_srv2_py'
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

def reply(q):
    return b"Domain: second\r\nfinal answer\r\n"
s = listen(43, '127.0.0.2')
log = open('q.43.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv2_py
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
python3 srv.py & waitfor ready.4343
python3 srv2.py & waitfor ready.43
bb whois -i -h 127.0.0.1 -p 4343 example.com
EOF_INNER
unshare -rn bash t_inner.sh
## whois redirect to self does not count [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"Domain Name: EXAMPLE.COM\r\nWhois Server: 127.0.0.1\r\nbody\r\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 example.com
EOF_INNER
unshare -rn bash t_inner.sh
## whois redirect only counts after the domain line [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"whois: 127.0.0.2\r\nDomain Name: EXAMPLE.COM\r\nbody\r\n"
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 example.com
EOF_INNER
unshare -rn bash t_inner.sh
## whois two domains [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"Domain: " + q
s = listen(4343, '127.0.0.1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h 127.0.0.1 -p 4343 a.com b.org; cat q.4343.log
EOF_INNER
unshare -rn bash t_inner.sh
## whois default server not reachable (no network) [timeout=20]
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
bb whois -p 43 example.com; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## whois connection refused [timeout=20]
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
bb whois -h 127.0.0.1 -p 4999 example.com; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## whois bad host [timeout=20]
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
bb whois -h 'a b' -p 43 example.com; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## whois host with bad port [timeout=20]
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
bb whois -h 127.0.0.1:99999 example.com; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## whois -p not a number [timeout=20]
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
bb whois -p x example.com; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## whois -p negative [timeout=20]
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
bb whois -p -1 example.com; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## whois ipv6 host [timeout=20]
cat > srv.py <<'EOF_srv_py'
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

def reply(q):
    return b"Domain Name: EXAMPLE.COM\r\nRegistrar: X\r\n"
s = listen(4343, '::1')
log = open('q.4343.log', 'ab', buffering=0)
while True:
    c, _ = s.accept()
    q = readline(c)
    log.write(q)
    c.sendall(reply(q))
    c.close()
EOF_srv_py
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
python3 srv.py & waitfor ready.4343
bb whois -h '[::1]' -p 4343 example.com; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## whois no operand is usage
bb whois; echo rc=$?
## whois bad option
bb whois -x example.com; echo rc=$?
## whois --help
bb whois --help; echo rc=$?
