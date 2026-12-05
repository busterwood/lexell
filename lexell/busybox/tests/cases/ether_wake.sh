## ether-wake unicast [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
python3 cap.py > cap.out & waitfor ready
bb ether-wake -i v0 00:11:22:33:44:55; echo rc=$?
wait; cat cap.out
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake broadcast [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
python3 cap.py > cap.out & waitfor ready
bb ether-wake -b -i v0 00:11:22:33:44:55; echo rc=$?
wait; cat cap.out
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake short mac digits [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
python3 cap.py > cap.out & waitfor ready
bb ether-wake -i v0 0:1:2:3:4:5; echo rc=$?
wait; cat cap.out
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake password mac [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
python3 cap.py > cap.out & waitfor ready
bb ether-wake -i v0 -p aa:bb:cc:dd 00:11:22:33:44:55; echo rc=$?
wait; cat cap.out
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake password mac six [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
python3 cap.py > cap.out & waitfor ready
bb ether-wake -i v0 -p aa:bb:cc:dd:ee:ff 00:11:22:33:44:55; echo rc=$?
wait; cat cap.out
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake password ip [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
python3 cap.py > cap.out & waitfor ready
bb ether-wake -i v0 -p 1.2.3.4 00:11:22:33:44:55; echo rc=$?
wait; cat cap.out
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake bad password [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
python3 cap.py > cap.out & waitfor ready
bb ether-wake -i v0 -p zz 00:11:22:33:44:55; echo rc=$?
wait; cat cap.out
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake short password [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
python3 cap.py > cap.out & waitfor ready
bb ether-wake -i v0 -p aa:bb 00:11:22:33:44:55; echo rc=$?
wait; cat cap.out
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake password with big numbers [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
python3 cap.py > cap.out & waitfor ready
bb ether-wake -i v0 -p 300.2.3.4 00:11:22:33:44:55; echo rc=$?
wait; cat cap.out
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake mac of a host from /etc/ethers [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
printf '# c\n00:aa:bb:cc:dd:ee myhost\n' > ethers; mount --bind ethers /etc/ethers 2>&1 || echo nobind
python3 cap.py > cap.out & waitfor ready
bb ether-wake -i v0 myhost; echo rc=$?
wait; cat cap.out
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake unknown host [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
bb ether-wake -i v0 nosuchhost 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake no mac [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
bb ether-wake -i v0 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake two macs [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
bb ether-wake -i v0 00:11:22:33:44:55 00:11:22:33:44:56 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake default eth0 missing [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
bb ether-wake 00:11:22:33:44:55 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake unknown interface [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
bb ether-wake -i nosuch0 00:11:22:33:44:55 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake a long interface name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
bb ether-wake -i abcdefghijklmnopqrstuvwxyz 00:11:22:33:44:55 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake loopback has no 6 byte address [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
bb ether-wake -i lo 00:11:22:33:44:55 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake interface down [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
ip link set v0 down; bb ether-wake -i v0 00:11:22:33:44:55 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake unknown option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
bb ether-wake -z 2>&1 | head -3
EOF_INNER
unshare -rn bash t_inner.sh
## ether-wake -p without argument [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
ip link add v0 type veth peer name v1
ip link set v0 address 02:00:00:00:00:0a; ip link set v1 address 02:00:00:00:00:0b
ip link set v0 up; ip link set v1 up
cat > cap.py <<'EOF_S'
import socket, sys, time
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.htons(0x0842))
s.bind(('v1', 0x0842)); s.settimeout(3)
open('ready', 'w').close()
try:
    d = s.recv(4096)
    print(len(d), d[:6].hex(), d[6:12].hex(), d[12:14].hex(), d[14:20].hex(), set(d[20:20+96][i:i+6].hex() for i in range(0, 96, 6)), d[116:].hex())
except Exception as e:
    print('nothing', type(e).__name__)
EOF_S
bb ether-wake -p 2>&1 | head -3
EOF_INNER
unshare -rn bash t_inner.sh
