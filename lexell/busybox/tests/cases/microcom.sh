## microcom prints what the device sends [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py echo & waitfor ready
bb microcom -t 2500 $(cat slave) < /dev/null; echo rc=$?
wait
EOF_INNER
unshare -rn bash t_inner.sh
## microcom sends stdin to the device [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py quiet & waitfor ready
(printf 'abc\n'; sleep 0.8) | bb microcom -t 1500 $(cat slave); echo rc=$?
kill %1; wait 2>/dev/null; cat master.out | od -An -c | head -5
EOF_INNER
unshare -rn bash t_inner.sh
## microcom ^X exits [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py quiet & waitfor ready
(printf 'ab\030cd'; sleep 1) | bb microcom $(cat slave); echo rc=$?
kill %1; wait 2>/dev/null; cat master.out | od -An -c | head -5
EOF_INNER
unshare -rn bash t_inner.sh
## microcom -X passes ^X [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py quiet & waitfor ready
(printf 'ab\030cd'; sleep 0.8) | bb microcom -X -t 1500 $(cat slave); echo rc=$?
kill %1; wait 2>/dev/null; cat master.out | od -An -c | head -5
EOF_INNER
unshare -rn bash t_inner.sh
## microcom ^@ sends a break [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py quiet & waitfor ready
(printf 'a\000b'; sleep 0.8) | bb microcom -t 1500 $(cat slave); echo rc=$?
kill %1; wait 2>/dev/null; cat master.out | od -An -c | head -5
EOF_INNER
unshare -rn bash t_inner.sh
## microcom -X passes ^@ [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py quiet & waitfor ready
(printf 'a\000b'; sleep 0.8) | bb microcom -X -t 1500 $(cat slave); echo rc=$?
kill %1; wait 2>/dev/null; cat master.out | od -An -c | head -5
EOF_INNER
unshare -rn bash t_inner.sh
## microcom -t times out [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py quiet & waitfor ready
{ time bb microcom -t 700 $(cat slave) < /dev/null; } 2>&1 | grep -v '^$\|user\|sys\|real'; echo rc=$?
kill %1; wait 2>/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## microcom -d delays after each byte [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py quiet & waitfor ready
(printf 'abc'; sleep 1) | bb microcom -d 50 -t 1500 $(cat slave); echo rc=$?
kill %1; wait 2>/dev/null; cat master.out | od -An -c | head -5
EOF_INNER
unshare -rn bash t_inner.sh
## microcom -s speed [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py quiet & waitfor ready
bb microcom -s 115200 -t 500 $(cat slave) < /dev/null; echo rc=$?
kill %1; wait 2>/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## microcom -s bad speed [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py quiet & waitfor ready
bb microcom -s 12345 -t 500 $(cat slave) < /dev/null 2>&1; echo rc=$?
kill %1; wait 2>/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## microcom -s not a number [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
bb microcom -s x /dev/null 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## microcom the device closes [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py close & waitfor ready
bb microcom -t 3000 $(cat slave) < /dev/null; echo rc=$?
wait
EOF_INNER
unshare -rn bash t_inner.sh
## microcom missing device [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
bb microcom /dev/nosuchtty 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## microcom device is not a tty [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
bb microcom /dev/null -t 300 2>&1 < /dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## microcom a regular file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
echo x > f; bb microcom f 2>&1 < /dev/null; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## microcom no device [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
bb microcom 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## microcom two devices [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
bb microcom a b 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## microcom creates a lock file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py quiet & waitfor ready
bb microcom -t 1000 $(cat slave) < /dev/null & P=$!
sleep 0.4; ls /var/lock | sed 's/[0-9]*$/N/'; cat /var/lock/LCK..* | sed -E 's/^ *[0-9]+$/PID/'; wait $P; echo rc=$?; ls /var/lock | wc -l
kill %1; wait 2>/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## microcom refuses a locked device [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py quiet & waitfor ready
name=$(basename $(cat slave)); echo 1 > /var/lock/LCK..$name
bb microcom -t 500 $(cat slave) < /dev/null 2>&1 | sed 's/LCK[^ ]*/LCK/'; echo rc=$?; ls /var/lock | wc -l
kill %1; wait 2>/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## microcom works without /var/lock [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
umount /var/lock; rmdir /var/lock 2>/dev/null; mount -t tmpfs tmpfs /mnt; mount --bind /mnt /var; python3 ptyd.py quiet & waitfor ready
bb microcom -t 500 $(cat slave) < /dev/null; echo rc=$?
kill %1; wait 2>/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## microcom TERM ends it with the signal number [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
ulimit -c 0
python3 ptyd.py quiet & waitfor ready
bb microcom $(cat slave) < /dev/null > out.txt 2>&1 & P=$!
sleep 0.5; kill -TERM $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; ls /var/lock | wc -l
kill %1; wait 2>/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## microcom INT ends it with the signal number [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
ulimit -c 0
python3 ptyd.py quiet & waitfor ready
bb microcom $(cat slave) < /dev/null > out.txt 2>&1 & P=$!
sleep 0.5; kill -INT $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; ls /var/lock | wc -l
kill %1; wait 2>/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## microcom HUP ends it with the signal number [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
ulimit -c 0
python3 ptyd.py quiet & waitfor ready
bb microcom $(cat slave) < /dev/null > out.txt 2>&1 & P=$!
sleep 0.5; kill -HUP $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; ls /var/lock | wc -l
kill %1; wait 2>/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## microcom PIPE ends it with the signal number [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
ulimit -c 0
python3 ptyd.py quiet & waitfor ready
bb microcom $(cat slave) < /dev/null > out.txt 2>&1 & P=$!
sleep 0.5; kill -PIPE $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; ls /var/lock | wc -l
kill %1; wait 2>/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## microcom USR1 ends it with the signal number [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
ulimit -c 0
python3 ptyd.py quiet & waitfor ready
bb microcom $(cat slave) < /dev/null > out.txt 2>&1 & P=$!
sleep 0.5; kill -USR1 $P; { wait $P; } 2>/dev/null; echo rc=$?; cat out.txt; ls /var/lock | wc -l
kill %1; wait 2>/dev/null
EOF_INNER
unshare -rn bash t_inner.sh
## microcom the device sends bytes [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py bytes & waitfor ready
bb microcom -t 2500 $(cat slave) < /dev/null | od -An -tx1 | head -6; wait
EOF_INNER
unshare -rn bash t_inner.sh
## microcom a flood from the device [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py flood & waitfor ready
bb microcom -t 2500 $(cat slave) < /dev/null | md5sum; wait
EOF_INNER
unshare -rn bash t_inner.sh
## microcom stdin at EOF keeps reading the device [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
[ -z "$IN_MNT" ] && { export IN_MNT=1; exec unshare -m bash t_inner.sh; }
mount -t tmpfs tmpfs /var/lock
cat > ptyd.py <<'EOF_S'
import os, pty, sys, time, select, termios
mode = sys.argv[1]
m, s = pty.openpty()
open('slave', 'w').write(os.ttyname(s))
open('ready', 'w').close()
out = open('master.out', 'wb')
t0 = time.time()
def pump(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([m], [], [], 0.05)
        if r:
            try: d = os.read(m, 1000)
            except OSError: return False
            out.write(d); out.flush()
    return True
if mode == 'echo':
    time.sleep(0.4); os.write(m, b'hello from device\r\n'); pump(1.5)
elif mode == 'quiet':
    pump(4)
elif mode == 'close':
    time.sleep(0.4); os.write(m, b'bye\n'); time.sleep(0.2); os.close(s); os.close(m)
elif mode == 'bytes':
    time.sleep(0.4); os.write(m, bytes(range(1, 40)) + b'\x00\xff\x7f'); pump(1.5)
elif mode == 'flood':
    time.sleep(0.4)
    for i in range(300): os.write(m, b'line %d of the flood\r\n' % i)
    pump(1.5)
EOF_S
python3 ptyd.py echo & waitfor ready
bb microcom -t 2500 $(cat slave) < /dev/null | od -An -c | head -3; wait
EOF_INNER
unshare -rn bash t_inner.sh
