## dumpleases -f default [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases -f file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
bb dumpleases -f l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases --file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
bb dumpleases --file l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases -r [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
bb dumpleases -r -f l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases --remaining [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
bb dumpleases --remaining -f l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases -a [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
bb dumpleases -a -f l | sed -E 's/[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DATE/'; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases --absolute [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
bb dumpleases --absolute -f l | sed -E 's/[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9:]{8} [0-9]{4}/DATE/'; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases -d [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
bb dumpleases -d -f l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases --decimal [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
bb dumpleases --decimal -f l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases -a -d [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
bb dumpleases -a -d -f l | sed -E 's/[0-9]{9,}$/N/'; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases -a and -r conflict [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
bb dumpleases -a -r -f l 2>&1 | head -3; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases -r and -a conflict [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
bb dumpleases -r -a -f l 2>&1 | head -3; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases operand is an error [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,0xaa,0xbb,0xcc], b'host1'), lease(90061, [192,168,1,200], [0xde,0xad,0xbe,0xef,0,1], b'a-long-hostname-xyz'), lease(0, [1,2,3,4], [0]*6, b'')])

EOF_P
bb dumpleases -f l extra 2>&1 | head -3; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases missing file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases missing file named [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())

EOF_P
bb dumpleases -f nosuch 2>&1; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases missing default file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())

EOF_P
bb dumpleases 2>&1; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases empty file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())

EOF_P
: > l; bb dumpleases -f l 2>&1; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases short header [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())

EOF_P
printf 'abc' > l; bb dumpleases -f l 2>&1; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases header only [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [])

EOF_P
bb dumpleases -f l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases truncated record is ignored [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,3,4,5], b'h')], raw=b'12345')

EOF_P
bb dumpleases -f l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases expired lease [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(5, [10,0,0,5], [0,1,2,3,4,5], b'h')], written=1000)

EOF_P
bb dumpleases -f l; bb dumpleases -a -d -f l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases lease file from the future [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,3,4,5], b'h')], written=4000000000)

EOF_P
bb dumpleases -f l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases unprintable host name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,3,4,5], b'a\x01b\xffc')])

EOF_P
bb dumpleases -f l | od -c | head -5
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases utf-8 host name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,3,4,5], 'h\u00e9llo'.encode())])

EOF_P
bb dumpleases -f l | od -c | head -5
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases full-width host name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(3600, [10,0,0,5], [0,1,2,3,4,5], b'x'*19)])

EOF_P
bb dumpleases -f l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases a day and more [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(86400, [10,0,0,5], [0,1,2,3,4,5], b'h'), lease(172800+3661, [10,0,0,6], [0,1,2,3,4,5], b'h'), lease(59, [10,0,0,7], [0,1,2,3,4,5], b'h')])

EOF_P
bb dumpleases -f l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases a big expiry [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())
write('l', [lease(0xffffffff, [255,255,255,255], [255]*6, b'h')])

EOF_P
bb dumpleases -f l; bb dumpleases -d -f l; echo rc=$?
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases unknown option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())

EOF_P
bb dumpleases -z 2>&1 | head -3
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
## dumpleases -f without an argument [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > mk.py <<'EOF_M'
import struct, sys, time
def lease(exp, ip, mac, host):
    return struct.pack('>I', exp) + bytes(ip) + bytes(mac) + host.ljust(20, b'\0')[:20] + b'\0\0'
def write(path, leases, written=None, raw=None):
    w = int(time.time()) + 100000 if written is None else written
    open(path, 'wb').write(struct.pack('>q', w) + b''.join(leases) + (raw or b''))
EOF_M
python3 - <<'EOF_P'
exec(open('mk.py').read())

EOF_P
bb dumpleases -f 2>&1 | head -3
cat <<'EOF_P'

EOF_P
EOF_INNER
unshare -rn bash t_inner.sh
