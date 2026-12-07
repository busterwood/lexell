## rdate -p prints the remote time [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py time 1700000000 & waitfor ready
TZ=UTC bb rdate -p 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate -p in another zone [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=Asia/Tokyo python3 ts.py time 1700000000 & waitfor ready
TZ=Asia/Tokyo bb rdate -p 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate -sp prints the remote time [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py time 1700000000 & waitfor ready
TZ=UTC bb rdate -sp 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate -ps prints the remote time [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py time 1700000000 & waitfor ready
TZ=UTC bb rdate -ps 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate without options tries to set the time [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py time 1700000000 & waitfor ready
TZ=UTC bb rdate 127.0.0.1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate -s tries to set the time [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py time 1700000000 & waitfor ready
TZ=UTC bb rdate -s 127.0.0.1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate the time of 1970 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py time 0 & waitfor ready
TZ=UTC bb rdate -p 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate the time of 2038 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py time 2147483648 & waitfor ready
TZ=UTC bb rdate -p 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate the time of 2106 wraps [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py time 4294967296 & waitfor ready
TZ=UTC bb rdate -p 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate far in the past is adjusted [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py time -100000000 & waitfor ready
TZ=UTC bb rdate -p 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate connection refused [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
bb rdate -p 127.0.0.1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate short read [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
python3 ts.py short & waitfor ready
bb rdate -p 127.0.0.1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate empty answer [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
python3 ts.py empty & waitfor ready
bb rdate -p 127.0.0.1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate a split answer is a short read [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
python3 ts.py split & waitfor ready
bb rdate -p 127.0.0.1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate reads only four bytes [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py long 1700000000 & waitfor ready
TZ=UTC bb rdate -p 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate times out after ten seconds [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
python3 ts.py hang & waitfor ready
bb rdate -p 127.0.0.1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate INT while waiting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
ulimit -c 0
python3 ts.py hang & waitfor ready
bb rdate -p 127.0.0.1 > out.txt 2>&1 & P=$!
sleep 0.5; kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt
EOF_INNER
unshare -rn bash t_inner.sh
## rdate TERM while waiting [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
ulimit -c 0
python3 ts.py hang & waitfor ready
bb rdate -p 127.0.0.1 > out.txt 2>&1 & P=$!
sleep 0.5; kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; rm -f out.txt
EOF_INNER
unshare -rn bash t_inner.sh
## rdate unknown host [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
bb rdate -p nosuch.invalid 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate bad address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
bb rdate -p 999.1.1.1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate with no host [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
bb rdate 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate -p with no host [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
bb rdate -p 2>&1 | head -3
EOF_INNER
unshare -rn bash t_inner.sh
## rdate unknown option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
bb rdate -z 127.0.0.1 2>&1 | head -3
EOF_INNER
unshare -rn bash t_inner.sh
## rdate extra operands are ignored [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py time 1700000000 & waitfor ready
TZ=UTC bb rdate -p 127.0.0.1 extra; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate a host name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py time 1700000000 & waitfor ready
TZ=UTC bb rdate -p localhost; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## rdate IPv6 loopback [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > ts.py <<'EOF_S'
import socket, struct, sys, time
mode = sys.argv[1]; val = int(sys.argv[2]) if len(sys.argv) > 2 else 0
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', 37)); s.listen(4); open('ready', 'w').close()
for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 1):
    c, _ = s.accept()
    if mode == 'time': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff))
    elif mode == 'short': c.sendall(b'\x01\x02')
    elif mode == 'empty': pass
    elif mode == 'hang': time.sleep(30)
    elif mode == 'split': c.sendall(b'\x01'); time.sleep(0.3); c.sendall(b'\x02\x03\x04')
    elif mode == 'long': c.sendall(struct.pack('>I', (val + 2208988800) & 0xffffffff) + b'extra')
    c.close()
EOF_S
TZ=UTC python3 ts.py time 1700000000 & waitfor ready
TZ=UTC bb rdate -p ::1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
