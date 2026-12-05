## nc connects, sends stdin, prints the reply [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
echo "from nc" | bb nc 127.0.0.1 5000; echo rc=$?; wait; cat got.5000
EOF_INNER
unshare -rn bash t_inner.sh
## nc stdin EOF half-closes so the server sees EOF [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 sink.py 5000 & waitlisten 5000
printf 'no newline' | bb nc 127.0.0.1 5000; echo rc=$?; wait; cat got.5000; echo
EOF_INNER
unshare -rn bash t_inner.sh
## nc empty stdin [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
bb nc 127.0.0.1 5000 </dev/null; echo rc=$?; wait; wc -c < got.5000
EOF_INNER
unshare -rn bash t_inner.sh
## nc receives a file from the server [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
seq 1 3000 > payload
python3 src.py 5000 payload & waitlisten 5000
bb nc 127.0.0.1 5000 </dev/null > out; echo rc=$?; wait; cmp out payload && echo same
EOF_INNER
unshare -rn bash t_inner.sh
## nc moves 3 MB both ways [timeout=30]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
seq 1 400000 | head -c 3000000 > payload
python3 sink.py 5000 & waitlisten 5000
bb nc 127.0.0.1 5000 < payload; echo rc=$?; wait; cmp got.5000 payload && echo same
EOF_INNER
unshare -rn bash t_inner.sh
## nc port by service name [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 80 & waitlisten 80
echo x | bb nc 127.0.0.1 http; echo rc=$?; wait; cat got.80
EOF_INNER
unshare -rn bash t_inner.sh
## nc bad service name [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc 127.0.0.1 nosuchservice; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc port out of range [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc 127.0.0.1 70000; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc connection refused with -v [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -v 127.0.0.1 1 </dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc connection refused -vv [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -vv 127.0.0.1 1 </dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc connection refused -n [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -nv 127.0.0.1 1 </dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc bad host [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -v 'bad host' 1 </dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc -v prints open and statistics with -vv [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
echo "from nc" | bb nc -vv 127.0.0.1 5000 2>&1 | norm; wait
EOF_INNER
unshare -rn bash t_inner.sh
## nc -v connect ipv6 [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
echo "x" | bb nc -vl -p 5000 ::1 > l.out 2> l.err &
waitlisten 5000
echo "hi" | bb nc -v ::1 5000 2>&1 | norm; wait; cat l.out; norm < l.err > l.n; rm l.err; cat l.n
EOF_INNER
unshare -rn bash t_inner.sh
## nc -l -p receives from a client [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -l -p 5000 > l.out < /dev/null &
waitlisten 5000
python3 client.py 5000; wait; cat l.out
EOF_INNER
unshare -rn bash t_inner.sh
## nc -l sends stdin to the client [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
echo "from listener" | bb nc -l -p 5000 > l.out &
waitlisten 5000
python3 client.py 5000; wait; cat l.out
EOF_INNER
unshare -rn bash t_inner.sh
## nc -lv prints listening and connect lines [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -lv -p 5000 > l.out 2> l.err < /dev/null &
waitlisten 5000
python3 client.py 5000 >/dev/null; wait; norm < l.err > l.n; rm l.err; cat l.n
EOF_INNER
unshare -rn bash t_inner.sh
## nc -lvn numeric [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -lvn -p 5000 > l.out 2> l.err < /dev/null &
waitlisten 5000
python3 client.py 5000 >/dev/null; wait; norm < l.err > l.n; rm l.err; cat l.n
EOF_INNER
unshare -rn bash t_inner.sh
## nc -l with local address [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -l -p 5000 127.0.0.1 > l.out < /dev/null &
waitlisten 5000
python3 client.py 5000 127.0.0.1; wait; cat l.out
EOF_INNER
unshare -rn bash t_inner.sh
## nc -s source address [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
echo x | bb nc -s 127.0.0.1 127.0.0.1 5000; echo rc=$?; wait
EOF_INNER
unshare -rn bash t_inner.sh
## nc -s with bad address [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -s 10.99.99.99 127.0.0.1 5000 </dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc -p local source port [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
echo x | bb nc -p 6001 127.0.0.1 5000; echo rc=$?; wait
EOF_INNER
unshare -rn bash t_inner.sh
## nc -p port in use [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
bb nc -l -p 6001 </dev/null >/dev/null & waitlisten 6001
echo x | bb nc -p 6001 127.0.0.1 5000; echo rc=$?; kill %2 2>/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## nc -p bad port [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -p nosuch 127.0.0.1 5000; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc -w timeout waiting for a connection [timeout=15]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -l -p 5000 -w 1 </dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc -wv timeout while listening [timeout=15]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -lv -p 5000 -w 1 </dev/null 2>&1 | norm; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc -w idle exit after stdin is closed [timeout=15]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 sink.py 5000 & waitlisten 5000
bb nc -w 1 127.0.0.1 5000 </dev/null; echo rc=$?; wait
EOF_INNER
unshare -rn bash t_inner.sh
## nc -w bad value [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -w x 127.0.0.1 1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc -i delays between lines [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 sink.py 5000 & waitlisten 5000
printf 'a\nb\nc\n' | bb nc -i 1 127.0.0.1 5000; echo rc=$?; wait; cat got.5000
EOF_INNER
unshare -rn bash t_inner.sh
## nc -i out of range [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -i 0 127.0.0.1 1; echo rc=$?; bb nc -i 70000 127.0.0.1 1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc -o hex dump of traffic [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
seq 1 10 | bb nc -o dump.txt 127.0.0.1 5000; echo rc=$?; wait; sort -s -k1,1 -o dump.txt dump.txt; cat dump.txt
EOF_INNER
unshare -rn bash t_inner.sh
## nc -o hex dump with binary and long data [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
head -c 100 /dev/zero | tr '\0' '\200' | bb nc -o dump.txt 127.0.0.1 5000; echo rc=$?; wait; sort -s -k1,1 -o dump.txt dump.txt; cat dump.txt
EOF_INNER
unshare -rn bash t_inner.sh
## nc -o bad file [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
echo x | bb nc -o /nonexistent/dir/f 127.0.0.1 5000; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc -z connect success [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
bb nc -zv 127.0.0.1 5000; echo rc=$?; wait
EOF_INNER
unshare -rn bash t_inner.sh
## nc -z connect refused [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -zv 127.0.0.1 1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc -e runs a program on connect [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
bb nc 127.0.0.1 5000 -e /bin/cat; echo rc=$?; wait; cat got.5000
EOF_INNER
unshare -rn bash t_inner.sh
## nc -e with arguments [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 sink.py 5000 & waitlisten 5000
bb nc 127.0.0.1 5000 -e echo one two; echo rc=$?; wait; cat got.5000
EOF_INNER
unshare -rn bash t_inner.sh
## nc -le serves a program once [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -l -p 5000 -e /bin/cat &
waitlisten 5000
python3 client.py 5000; wait
EOF_INNER
unshare -rn bash t_inner.sh
## nc -l -e option cluster form [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -p 5000 -nle /bin/cat 2>&1 &
waitlisten 5000
python3 client.py 5000; wait
EOF_INNER
unshare -rn bash t_inner.sh
## nc -lke persistent server [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -lk -p 5000 -e /bin/cat &
waitlisten 5000
python3 client.py 5000; python3 client.py 5000; kill %1
EOF_INNER
unshare -rn bash t_inner.sh
## nc -ll persistent server [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -ll -p 5000 -e /bin/cat &
waitlisten 5000
python3 client.py 5000; python3 client.py 5000; kill %1
EOF_INNER
unshare -rn bash t_inner.sh
## nc -e program not found [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
bb nc 127.0.0.1 5000 -e /nonexistent; echo rc=$?; wait
EOF_INNER
unshare -rn bash t_inner.sh
## nc -e not executable [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 echo.py 5000 & waitlisten 5000
: > noexec
bb nc 127.0.0.1 5000 -e ./noexec; echo rc=$?; wait
EOF_INNER
unshare -rn bash t_inner.sh
## nc -u sends a datagram and gets the reply [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 udpsrv.py 5000 & waitudp 5000
echo "udp from nc" | bb nc -u -w 2 127.0.0.1 5000; echo rc=$?; wait; cat got.5000
EOF_INNER
unshare -rn bash t_inner.sh
## nc -ul receives datagrams [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
echo "udp reply from nc" | bb nc -ul -p 5000 -w 2 > l.out &
waitudp 5000
python3 udpcli.py 5000; wait; cat l.out
EOF_INNER
unshare -rn bash t_inner.sh
## nc -ulv prints listening and connect [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -ulv -p 5000 -w 2 > l.out 2>l.err </dev/null &
waitudp 5000
python3 udpcli.py 5000; wait; cat l.out; norm < l.err > l.n; rm l.err; cat l.n
EOF_INNER
unshare -rn bash t_inner.sh
## nc -uz [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 udpsrv.py 5000 & waitudp 5000
bb nc -uz -w 1 127.0.0.1 5000; echo rc=$?; wait; cat got.5000 | od -c
EOF_INNER
unshare -rn bash t_inner.sh
## nc -ub broadcast flag accepted [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 udpsrv.py 5000 & waitudp 5000
echo x | bb nc -ub -w 2 127.0.0.1 5000; echo rc=$?; wait
EOF_INNER
unshare -rn bash t_inner.sh
## nc listen: connection from wrong port is ignored [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -lvn -p 5000 127.0.0.1 7777 > l.out 2> l.err < /dev/null &
waitlisten 5000
python3 - <<'PY'
import socket
s = socket.socket(); s.connect(('127.0.0.1', 5000)); s.close()
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1', 7777)); s.connect(('127.0.0.1', 5000)); s.sendall(b'right port\n'); s.close()
PY
wait; cat l.out; norm < l.err > l.n; rm l.err; cat l.n
EOF_INNER
unshare -rn bash t_inner.sh
## nc listen: remote port 0 accepts any source port [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -ln -p 5000 127.0.0.1 > l.out < /dev/null &
waitlisten 5000
python3 client.py 5000; wait; cat l.out
EOF_INNER
unshare -rn bash t_inner.sh
## nc -k and -l -e usage mixes [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -l 1.2.3.4 5 6; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc no arguments is usage [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc one argument is usage [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc 127.0.0.1 </dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc three arguments is usage [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc a b c; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc bad option [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -X 127.0.0.1 1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc --help [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc --help; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc -s needs an argument [timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc -s; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nc client connect failing without -v and a port (skipped: the reference prints an uninitialised string and crashes) [skip,timeout=20]
cat > echo.py <<'EOF_echo_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
c.sendall(b"hello from server\n")
data = b""
while True:
    try: d = c.recv(4096)
    except ConnectionResetError: break
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_echo_py
cat > sink.py <<'EOF_sink_py'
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

port = int(sys.argv[1])
s = listen(port)
c, a = s.accept()
data = b""
while True:
    d = c.recv(65536)
    if not d: break
    data += d
open("got.%d" % port, "wb").write(data)
c.close()
EOF_sink_py
cat > src.py <<'EOF_src_py'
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

port = int(sys.argv[1]); payload = open(sys.argv[2],'rb').read()
s = listen(port)
c, a = s.accept()
c.sendall(payload)
c.shutdown(socket.SHUT_WR)
while c.recv(4096): pass
EOF_src_py
cat > client.py <<'EOF_client_py'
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

port = int(sys.argv[1]); host = sys.argv[2] if len(sys.argv) > 2 else '127.0.0.1'
s = socket.create_connection((host, port))
s.sendall(b"hi from client\n")
s.shutdown(socket.SHUT_WR)
out = b""
while True:
    d = s.recv(4096)
    if not d: break
    out += d
sys.stdout.buffer.write(b"client got: " + out)
EOF_client_py
cat > udpsrv.py <<'EOF_udpsrv_py'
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

port = int(sys.argv[1])
s = listen(port, proto=socket.SOCK_DGRAM)
d, a = s.recvfrom(4096)
open("got.%d" % port, "wb").write(d)
s.sendto(b"udp reply\n", a)
d, a = s.recvfrom(4096)
open("got2.%d" % port, "wb").write(d)
EOF_udpsrv_py
cat > udpcli.py <<'EOF_udpcli_py'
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

port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', int(sys.argv[2]))) if len(sys.argv) > 2 else None
s.sendto(b"udp hello\n", ('127.0.0.1', port))
s.settimeout(5)
try:
    d, a = s.recvfrom(4096)
    sys.stdout.buffer.write(b"client got: " + d)
except socket.timeout:
    print("no reply")
EOF_udpcli_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nc 127.0.0.1 1 </dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
