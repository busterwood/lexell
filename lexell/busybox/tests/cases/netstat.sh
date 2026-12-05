## netstat  [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat  2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -n [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -n 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -a [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -a 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -an [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -an 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -l [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -l 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -ln [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -ln 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -t [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -t 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tn [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tn 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -ta [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -ta 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tl [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tl 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tln [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tln 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -u [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -u 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -un [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -un 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -ua [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -ua 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -ul [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -ul 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -uln [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -uln 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -w [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -w 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -wn [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -wn 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -wa [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -wa 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -wl [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -wl 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -x [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -x 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -xn [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -xn 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -xa [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -xa 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -xl [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -xl 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -xla [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -xla 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -e [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -e 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -en [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -en 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -ae [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -ae 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -ane [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -ane 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -lne [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -lne 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tane [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tane 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tule [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tule 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -W [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -W 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -nW [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -nW 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -anW [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -anW 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tanW [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tanW 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -uanW [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -uanW 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -ap [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -ap 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -lnp [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -lnp 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tlnp [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tlnp 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tanp [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tanp 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -uanp [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -uanp 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -xanp [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -xanp 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -wanp [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -wanp 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -anpe [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -anpe 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tuwx [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tuwx 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tuwxa [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tuwxa 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tuwxl [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tuwxl 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tx [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tx 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -ux [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -ux 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -uw [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -uw 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tw [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tw 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tu [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tu 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -tlu [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tlu 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -l -a [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -l -a 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -t -u -a -n [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -t -u -a -n 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -r [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -r 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -rn [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -rn 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -rn with routes [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
ip link add d0 address 02:00:00:00:00:01 type dummy; ip link set d0 up; ip addr add 10.1.0.1/24 dev d0; ip route add 10.9.0.0/16 via 10.1.0.2 metric 5; ip route add default via 10.1.0.2
bb netstat -rn; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -r names [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
ip link add d0 address 02:00:00:00:00:01 type dummy; ip link set d0 up; ip addr add 127.0.0.2/8 dev d0 2>/dev/null; ip addr add 10.1.0.1/24 dev d0; ip route add 10.9.0.0/16 via 10.1.0.2 metric 5
bb netstat -r; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -rne [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
ip link add d0 address 02:00:00:00:00:01 type dummy; ip link set d0 up; ip addr add 10.1.0.1/24 dev d0; ip route add 10.9.0.0/16 via 10.1.0.2 metric 5
bb netstat -rne; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -rW [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
ip link add d0 address 02:00:00:00:00:01 type dummy; ip link set d0 up; ip addr add 10.1.0.1/24 dev d0
bb netstat -rnW; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -rn ipv6 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
ip link add d0 address 02:00:00:00:00:01 type dummy; ip link set d0 up; ip addr add 10.1.0.1/24 dev d0; ip -6 addr add fd00::1/64 dev d0 nodad; ip -6 route add fd01::/64 via fd00::2
bb netstat -rn; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## netstat bad option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -z 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat extra arg [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat foo 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -p other uid sees nothing [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tlnp 2>&1 | grep -c 4001
EOF_INNER
unshare -rn bash t_inner.sh
## netstat service names [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
printf 'echo 4001/tcp\nechoudp 4002/udp\n' > svc; unshare -m bash -c 'mount --bind svc /etc/services && bb netstat -tul; bb netstat -tuln' 2>&1 | inorm | sort
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -a ipv6 wide [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tuaW 2>&1 | inorm | sort; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat in empty netns [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
kill $SRV; wait $SRV 2>/dev/null; bb netstat -a 2>&1 | inorm | sort; bb netstat -ap | inorm | sort; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -ae uid [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tane 2>&1 | inorm | sort | head -12; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## netstat -ate names [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
bb netstat -tae 2>&1 | inorm | sort | head -12
EOF_INNER
unshare -rn bash t_inner.sh
## netstat time_wait [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > srv.py <<'EOF_PY'
import socket, os, time, signal, sys
signal.alarm(25)
keep = []
t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind(('127.0.0.1', 4001)); t.listen(5); keep.append(t)
t6 = socket.socket(socket.AF_INET6); t6.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1); t6.bind(('::1', 4003)); t6.listen(5); keep.append(t6)
tw = socket.socket(); tw.bind(('0.0.0.0', 80)); tw.listen(5); keep.append(tw)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind(('127.0.0.1', 4002)); keep.append(u)
u6 = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); u6.bind(('::', 4004)); keep.append(u6)
try:
    r = socket.socket(socket.AF_INET, socket.SOCK_RAW, 253); keep.append(r)
except Exception: pass
for p in ('us.sock', 'ud.sock'):
    try: os.unlink(p)
    except OSError: pass
us = socket.socket(socket.AF_UNIX); us.bind(os.path.abspath('us.sock')); us.listen(5); keep.append(us)
ud = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM); ud.bind(os.path.abspath('ud.sock')); keep.append(ud)
ab = socket.socket(socket.AF_UNIX); ab.bind('\0abstract_x'); ab.listen(2); keep.append(ab)
c = socket.socket(); c.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); c.bind(('127.0.0.1', 4005)); c.connect(('127.0.0.1', 4001)); keep.append(c)
a, _ = t.accept(); keep.append(a)
uc = socket.socket(socket.AF_UNIX); uc.connect(os.path.abspath('us.sock')); keep.append(uc)
ua, _ = us.accept(); keep.append(ua)
open('ready', 'w').close()
time.sleep(25)
EOF_PY
rm -f ready; python3 srv.py & SRV=$!
waitfor ready
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/ [0-9]{5,}\/python3/ PID\/python3/; s/ +[0-9]+ +[0-9]+ +(\[|\/)/ INODE \1/'; }
inorm() { sed -E 's/ [0-9]{4,}( +)/ INO\1/; s/:[0-9]{5}\b/:PORT/g; s/[0-9]+\/python3/PID\/python3/'; }
python3 - <<'EOP'
import socket
s=socket.socket();s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1);s.bind(('127.0.0.1',4010));s.listen(1)
c=socket.socket();c.connect(('127.0.0.1',4010));a,_=s.accept();a.close();c.recv(1);c.close()
EOP
bb netstat -tan 2>&1 | inorm | sort | grep -c TIME_WAIT
EOF_INNER
unshare -rn bash t_inner.sh
