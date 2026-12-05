## fakeidentd basic [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
cli '6191, 113\r\n'; cli '1,2\n'; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd custom string [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1 foo & S=$!; waitport 113
cli '1,2\r\n'; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd long string [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1 AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA & S=$!; waitport 113
cli '1,2\r\n'; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd split query [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
cli '12,' 'sleep:0.3' '34\r\n'; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd cr only [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
cli 'abc\r'; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd shutdown no newline [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
cli 'abc' shut; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd immediate close [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
cli shut; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd long query [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
cli 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\r\n'; cli 'yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy'; cli 'zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz\n'; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd nul in query [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
cli 'ab\x00cd\r\n'; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd text after newline [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
cli 'a\r\nb\r\n'; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd several clients [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
for i in 1 2 3 4 5; do cli "$i,$i\\r\\n"; done; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd concurrent clients [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
(cli '1,1' 'sleep:0.5' '\n' &) ; sleep 0.1; cli '2,2\n'; sleep 1; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd -b other address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
ip link add d0 type dummy; ip link set d0 up; ip addr add 10.5.0.1/24 dev d0
bb fakeidentd -f -b 10.5.0.1 & S=$!; sleep 0.5; ss -ltn | grep -c '10.5.0.1:113'; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd port in use [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
bb fakeidentd -f -b 127.0.0.1 2>&1; echo rc=$?; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd bad bind address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 999.1.1.1 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd bad option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -z 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd daemonizes [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -b 127.0.0.1 hello; echo rc=$?; waitport 113; cli '1,2\n'; kill $(ss -ltnp | sed -n 's/.*pid=\([0-9]*\).*/\1/p' | head -1)
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd -i [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
printf '1,2\r\n' | bb fakeidentd -i; echo rc=$?
printf '1,2\n' | bb fakeidentd -i foo; echo rc=$?
printf 'ab' | bb fakeidentd -i; echo rc=$?
bb fakeidentd -i </dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd -i split [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
(printf '12,'; sleep 0.3; printf '34\r\n') | bb fakeidentd -i; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd -i long [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
python3 -c "print('x'*100)" | bb fakeidentd -i; echo rc=$?
python3 -c "import sys; sys.stdout.write('x'*59)" | bb fakeidentd -i; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd -i timeout [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bash -c 'sleep 30 | "$BB_LINKS/fakeidentd" -i' 2>&1 | sed -E 's/[0-9]+ (Alarm|Done)/N \1/'; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd -if [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
printf '1,2\n' | bb fakeidentd -if bar; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd -w [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
python3 - <<'EOP'
import socket, subprocess, os, sys
l = socket.socket(); l.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); l.bind(('127.0.0.1', 113)); l.listen(5)
env = dict(os.environ)
bb = os.environ['BB_LINKS'] + '/fakeidentd'
p = subprocess.Popen([bb, '-w', 'wwuser'], stdin=l.fileno(), pass_fds=[])
c = socket.socket(); c.connect(('127.0.0.1', 113)); c.sendall(b'7,8\r\n'); print(c.recv(100))
c2 = socket.socket(); c2.connect(('127.0.0.1', 113)); c2.sendall(b'9,9\r\n'); print(c2.recv(100))
print('alive', p.poll() is None)
c.close(); c2.close()
import time; time.sleep(21); print('rc', p.poll())
EOP
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd idle peer dropped [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
python3 - <<'EOP'
import socket, time
s = socket.socket(); s.settimeout(30); s.connect(('127.0.0.1', 113)); s.sendall(b'12')
t0 = time.time()
d = s.recv(100)
print(repr(d), 18 <= time.time() - t0 <= 25)
EOP
kill $S
EOF_INNER
unshare -rn bash t_inner.sh
## fakeidentd SIGPIPE ignored [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cli() { python3 - "$@" <<'EOP'
import socket, sys, time
port = 113
parts = sys.argv[1:]
s = socket.socket(); s.settimeout(5); s.connect(('127.0.0.1', port))
for p in parts:
    if p.startswith('sleep:'): time.sleep(float(p[6:])); continue
    if p == 'shut': s.shutdown(socket.SHUT_WR); continue
    s.sendall(p.encode().decode('unicode_escape').encode('latin1'))
out = b''
try:
    while True:
        d = s.recv(4096)
        if not d: break
        out += d
except socket.timeout: out += b'<timeout>'
print(repr(out))
EOP
}
bb fakeidentd -f -b 127.0.0.1  & S=$!; waitport 113
python3 -c "import socket,struct; s=socket.socket(); s.connect(('127.0.0.1',113)); s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack('ii',1,0)); s.send(b'1,2\r\n'); s.close()"; sleep 0.3; cli '3,4\n'; kill $S
EOF_INNER
unshare -rn bash t_inner.sh
