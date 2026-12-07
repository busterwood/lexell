## telnet plain session [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 plain & waitfor ready.23
printf 'user\nquit\n' | bb telnet 127.0.0.1 23; echo rc=$?; wait; cat -v rx.23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet port argument [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 2323 plain & waitfor ready.2323
printf 'quit\n' | bb telnet 127.0.0.1 2323; echo rc=$?; wait; cat rx.2323
EOF_INNER
unshare -rn bash t_inner.sh
## telnet service name port [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 plain & waitfor ready.23
printf 'quit\n' | bb telnet 127.0.0.1 telnet; echo rc=$?; wait; cat rx.23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet bad port [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
bb telnet 127.0.0.1 nosuchsvc; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnet connection refused [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
bb telnet 127.0.0.1 2323; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnet bad host [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
bb telnet 'no such host' 23; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnet no arguments is usage [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
bb telnet; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnet extra arguments is usage [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
bb telnet 127.0.0.1 23 extra; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnet --help [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
bb telnet --help; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnet unknown option [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
bb telnet -x 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## telnet server negotiates options [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 negotiate & waitfor ready.23
printf 'quit\n' | TERM=vt100 COLUMNS=100 LINES=30 bb telnet 127.0.0.1 23; echo rc=$?; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet -l sends USER via NEW-ENVIRON [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 negotiate & waitfor ready.23
printf 'quit\n' | TERM=ansi COLUMNS=80 LINES=24 bb telnet -l bob 127.0.0.1 23 >/dev/null; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet -a takes USER from the environment [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 negotiate & waitfor ready.23
printf 'quit\n' | USER=alice TERM=ansi COLUMNS=80 LINES=24 bb telnet -a 127.0.0.1 23 >/dev/null; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet -a -l uses -l [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 negotiate & waitfor ready.23
printf 'quit\n' | USER=alice TERM=ansi COLUMNS=80 LINES=24 bb telnet -a -l carol 127.0.0.1 23 >/dev/null; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet without TERM sends no terminal type [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 negotiate & waitfor ready.23
printf 'quit\n' | env -u TERM COLUMNS=80 LINES=24 bb telnet 127.0.0.1 23 >/dev/null; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet NAWS escapes IAC bytes in the size [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 negotiate & waitfor ready.23
printf 'quit\n' | TERM=x COLUMNS=255 LINES=255 bb telnet 127.0.0.1 23 >/dev/null; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet NAWS default size [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 negotiate & waitfor ready.23
printf 'quit\n' | TERM=x COLUMNS=1 LINES=1 bb telnet 127.0.0.1 23 >/dev/null; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet DO SGA is confirmed once [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 sga & waitfor ready.23
printf 'quit\n' | TERM=x COLUMNS=80 LINES=24 bb telnet 127.0.0.1 23; echo rc=$?; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet WONT ECHO is confirmed [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 echo-off & waitfor ready.23
printf 'quit\n' | TERM=x COLUMNS=80 LINES=24 bb telnet 127.0.0.1 23; echo rc=$?; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet echo on then off [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 echo-on-off & waitfor ready.23
printf 'quit\n' | TERM=x COLUMNS=80 LINES=24 bb telnet 127.0.0.1 23; echo rc=$?; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet terminal type subnegotiation request is skipped [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 ttype-sb & waitfor ready.23
printf 'quit\n' | TERM=x COLUMNS=80 LINES=24 bb telnet 127.0.0.1 23; echo rc=$?; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet decodes IAC IAC, CR NUL and unknown commands [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 iac & waitfor ready.23
printf 'quit\n' | bb telnet 127.0.0.1 23 | od -c | head; wait
EOF_INNER
unshare -rn bash t_inner.sh
## telnet decodes IAC sequences split across reads [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 split-iac & waitfor ready.23
printf 'quit\n' | bb telnet 127.0.0.1 23 | od -c | head; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet unterminated subnegotiation resumes after 255 bytes [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 sb-unterminated & waitfor ready.23
printf 'quit\n' | bb telnet 127.0.0.1 23 | od -c | tail -4; wait
EOF_INNER
unshare -rn bash t_inner.sh
## telnet subnegotiation is skipped [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 sb-text & waitfor ready.23
printf 'quit\n' | bb telnet 127.0.0.1 23; wait
EOF_INNER
unshare -rn bash t_inner.sh
## telnet subnegotiation with IAC inside [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 sb-iac-other & waitfor ready.23
printf 'quit\n' | bb telnet 127.0.0.1 23; wait
EOF_INNER
unshare -rn bash t_inner.sh
## telnet DONT, DO ECHO and unknown options [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 dont-do & waitfor ready.23
printf 'quit\n' | TERM=x COLUMNS=80 LINES=24 bb telnet 127.0.0.1 23; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet server closes the connection [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 close & waitfor ready.23
sleep 1 | bb telnet 127.0.0.1 23; echo rc=$?; wait
EOF_INNER
unshare -rn bash t_inner.sh
## telnet stdin end of file shuts the sending side [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 banner-then-close & waitfor ready.23
bb telnet 127.0.0.1 23 </dev/null; echo rc=$?; wait
EOF_INNER
unshare -rn bash t_inner.sh
## telnet expands CR, LF and IAC from stdin [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 silent & waitfor ready.23
printf 'a\nb\rc\r\nd\377e\n' | bb telnet 127.0.0.1 23 >/dev/null; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet receives much data [timeout=30]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 big & waitfor ready.23
bb telnet 127.0.0.1 23 </dev/null | wc -c; wait
EOF_INNER
unshare -rn bash t_inner.sh
## telnet receives many IAC IAC pairs [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 bigiac & waitfor ready.23
bb telnet 127.0.0.1 23 </dev/null | wc -c; wait
EOF_INNER
unshare -rn bash t_inner.sh
## telnet sends much data [timeout=30]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 silent & waitfor ready.23
seq 1 30000 | bb telnet 127.0.0.1 23 >/dev/null; wait; wc -c < rx.23
EOF_INNER
unshare -rn bash t_inner.sh
## telnet escape key then e exits [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 silent & waitfor ready.23
printf 'abc\035e' | bb telnet 127.0.0.1 23; echo rc=$?; wait; cat -v rx.23; echo
EOF_INNER
unshare -rn bash t_inner.sh
## telnet escape key then end of file exits [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 silent & waitfor ready.23
printf 'abc\035' | bb telnet 127.0.0.1 23; echo rc=$?; wait; cat -v rx.23; echo
EOF_INNER
unshare -rn bash t_inner.sh
## telnet escape key then c [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 silent & waitfor ready.23
printf 'ab\035cde\n' | bb telnet 127.0.0.1 23; echo rc=$?; wait; cat -v rx.23; echo
EOF_INNER
unshare -rn bash t_inner.sh
## telnet escape key then l [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 silent & waitfor ready.23
printf 'ab\035lde\n' | bb telnet 127.0.0.1 23; echo rc=$?; wait; cat -v rx.23; echo
EOF_INNER
unshare -rn bash t_inner.sh
## telnet escape key then another key continues [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
python3 srv.py 23 silent & waitfor ready.23
printf 'ab\035xde\n' | bb telnet 127.0.0.1 23; echo rc=$?; wait; cat -v rx.23; echo
EOF_INNER
unshare -rn bash t_inner.sh
## telnet escape key with echo negotiated: l goes to line mode [timeout=20]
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

port = int(sys.argv[1]); script = sys.argv[2] if len(sys.argv) > 2 else 'plain'
s = listen(port)
c, a = s.accept()
c.settimeout(5)
def send(b): c.sendall(b); time.sleep(0.15)
rx = b''
IAC, DONT, DO, WONT, WILL, SB, SE = 255, 254, 253, 252, 251, 250, 240
if script == 'plain':
    send(b'login: ')
elif script == 'negotiate':
    send(bytes([IAC, WILL, 1, IAC, WILL, 3, IAC, DO, 24, IAC, DO, 31, IAC, DO, 39]) + b'hello\r\n')
elif script == 'sga':
    send(bytes([IAC, WILL, 3]) + b'sga\r\n')
elif script == 'echo-off':
    send(bytes([IAC, WONT, 1]) + b'wont echo\r\n')
elif script == 'echo-on-off':
    send(bytes([IAC, WILL, 1]) + b'on\r\n'); send(bytes([IAC, WONT, 1]) + b'off\r\n')
elif script == 'ttype-sb':
    send(bytes([IAC, DO, 24]) + b'x\r\n')
    send(bytes([IAC, SB, 24, 1, IAC, SE]) + b'y\r\n')
elif script == 'iac':
    send(b'a' + bytes([IAC, IAC]) + b'b' + bytes([IAC, 241]) + b'c\r\x00d\re\r\nf\r\r\x00g\n')
elif script == 'split-iac':
    c.sendall(b'a' + bytes([IAC])); time.sleep(0.2); c.sendall(bytes([WILL])); time.sleep(0.2); c.sendall(bytes([1]) + b'b\r'); time.sleep(0.2); c.sendall(b'\x00c'); time.sleep(0.2)
elif script == 'sb-unterminated':
    send(bytes([IAC, SB, 24, 0]) + b'x' * 300 + b'visible\r\n')
elif script == 'sb-text':
    send(bytes([IAC, SB, 31, 0, 80, 0, 24, IAC, SE]) + b'after-sb\r\n')
elif script == 'sb-iac-other':
    send(bytes([IAC, SB, 31, IAC, 5, 7, IAC, SE]) + b'after\r\n')
elif script == 'dont-do':
    send(bytes([IAC, DONT, 1, IAC, DO, 1, IAC, WILL, 99, IAC, DO, 99]) + b'ignored\r\n')
elif script == 'close':
    send(b'bye\r\n'); c.close(); sys.exit()
elif script == 'big':
    for i in range(300): c.sendall((b'line %05d ' % i) + b'x' * 1000 + b'\r\n')
elif script == 'bigiac':
    c.sendall((bytes([IAC, IAC]) * 2000) + b'end\r\n')
elif script == 'silent':
    pass
elif script == 'banner-then-close':
    send(b'x'); c.shutdown(socket.SHUT_WR)
try:
    while True:
        d = c.recv(65536)
        if not d: break
        rx += d
        if script == 'plain' and rx.endswith(b'\n') and b'quit' in rx: break
except Exception: pass
open('rx.%d' % port, 'wb').write(rx)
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
hex() { od -An -tx1 -v rx.$1 | tr -d '\n'; echo; }
python3 srv.py 23 negotiate & waitfor ready.23
printf 'ab\035lcd\n' | TERM=x COLUMNS=80 LINES=24 bb telnet 127.0.0.1 23; echo rc=$?; wait; hex 23
EOF_INNER
unshare -rn bash t_inner.sh
