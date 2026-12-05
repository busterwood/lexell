## dnsd A query found [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('host1.example.com'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd A query mixed case [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('HOST1.EXAMPLE.COM')); print(query('host2.example.com')); print(query('Host2.Example.Com'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd A query not found [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('nosuch.example.com'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd wildcard answers every A query [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('anything.at.all')); print(query('host1.example.com'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd first match wins [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('dup.example.com'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd single label [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
short 10.0.0.3
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('short')); print(query('alpha'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd PTR found [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query(ptr('10.0.0.1'), 12)); print(query(ptr('10.0.0.2'), 12))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd PTR not found [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query(ptr('10.0.0.77'), 12))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd PTR prefix matching [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query(ptr('10.0.0.1')+'x', 12)); print(query('1.0.0.10', 12))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd PTR wildcard has no answer [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query(ptr('10.9.9.9'), 12))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd AAAA not implemented [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('host1.example.com', 28))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd class not IN [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('host1.example.com', 1, 3))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd opcode not 0 [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('host1.example.com', flags=0x0800)); print(query('host1.example.com', flags=0x1000))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd response packet ignored [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('host1.example.com', flags=0x8100))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd zero queries [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('host1.example.com', qd=0))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd short packets [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('', raw=b'\x00' * 5)); print(query('', raw=b'\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00')); print(query('', raw=b'\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00\x04host'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd oversized packet [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('', raw=b'\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00' + b'\x3f' + b'a' * 600))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd packet of exactly 512 bytes [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('', raw=b'\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00' + b'\x3f' + b'a' * 63 + b'\x3f' + b'b' * 63 + b'\x3f' + b'c' * 63 + b'\x3f' + b'd' * 63 + b'\x3f' + b'e' * 63 + b'\x3f' + b'f' * 63 + b'\x3f' + b'g' * 63 + b'\x00\x00\x01\x00\x01')[:512])
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd packet of 513 bytes [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
# comment
host1.example.com 10.0.0.1
Host2.Example.com 10.0.0.2   # trailing comment
*  10.9.9.9
bogus 999.1.1.1
short 10.0.0.3
dup.example.com 10.0.0.4
dup.example.com 10.0.0.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('', raw=b'\x00' * 513))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd reply too big [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
*  10.9.9.9
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('x' * 60 + '.' + 'y' * 60 + '.' + 'z' * 60 + '.' + 'w' * 60 + '.' + 'v' * 60 + '.' + 'u' * 60 + '.' + 't' * 50))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd flags are kept and the id [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('alpha', flags=0x0100, ident=0xbeef)); print(query('alpha', flags=0x0000, ident=1)); print(query('alpha', flags=0x0110, ident=2)); print(query('alpha', flags=0x0020, ident=3))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd answer counts in the query are kept on errors [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
import struct; print(query('', raw=struct.pack('>HHHHHH', 7, 0x0100, 1, 5, 6, 7) + name('zzz') + struct.pack('>HH', 28, 1))); print(query('', raw=struct.pack('>HHHHHH', 7, 0x0100, 1, 5, 6, 7) + name('alpha') + struct.pack('>HH', 1, 1)))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd query with more than one question [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('alpha', qd=2, extra=b'\x01b\x00\x00\x01\x00\x01'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd trailing garbage after the question [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('alpha', extra=b'garbage'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd name without terminator [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
import struct; print(query('', raw=struct.pack('>HHHHHH', 7, 0x0100, 1, 0, 0, 0) + b'\x05alpha'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd compressed pointer name [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
import struct; print(query('', raw=struct.pack('>HHHHHH', 7, 0x0100, 1, 0, 0, 0) + b'\x05alpha\xc0\x0c' + struct.pack('>HH', 1, 1)))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd -v [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
bad 1.2.3
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1 -v >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('alpha')); print(query('nosuch')); print(query('alpha', 28)); print(query('alpha', flags=0x8000)); print(query('alpha', qd=0))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd -s drops error replies [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1 -s >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('alpha')); print(query('nosuch')); print(query('alpha', 28)); print(query('alpha', cls=2))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd -s -v [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1 -s -v >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('nosuch')); print(query('alpha'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd -t ttl [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1 -t 7 >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('alpha'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd -t large ttl [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1 -t 4294967295 >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('alpha'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd -t 0 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -t 0 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd -t too big [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -t 4294967296 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd -t junk [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -t abc 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd -p 0 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -p 0 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd -p too big [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -p 65536 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd missing config file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c /nonexistent -p 5353 -i 127.0.0.1 >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('alpha'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd config from stdin [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
printf 'alpha 1.2.3.4\n' | bb dnsd -c - -p 5353 -i 127.0.0.1 >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('alpha'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd config with tabs and long lines [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
tab.example		10.1.1.1
# only a comment

   
longxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx 10.2.2.2
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('tab.example'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd config with a third token [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4 extra stuff
beta
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('alpha'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd config names with dots at the ends [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
.a.b 1.1.1.1
c. 2.2.2.2
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('a.b')); print(query('')); print(query('c'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd config with an ip in inet_aton forms [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
a 127.1
b 0x7f000001
c 2130706433
d 1.2.3
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('a')); print(query('b')); print(query('c')); print(query('d'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd bind to other address [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
ip link add d0 type dummy; ip link set d0 up; ip addr add 10.5.0.1/24 dev d0
bb dnsd -c dnsd.conf -p 5353 -i 10.5.0.1 >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('alpha', host='10.5.0.1'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd reply from the addressed address [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
ip link add d0 type dummy; ip link set d0 up; ip addr add 10.5.0.1/24 dev d0; ip addr add 10.5.0.2/24 dev d0
bb dnsd -c dnsd.conf -p 5353 -i 0.0.0.0 >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())

import socket, struct
for h in ('10.5.0.1', '10.5.0.2', '127.0.0.1'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(2)
    s.sendto(struct.pack('>HHHHHH', 1, 0x100, 1, 0, 0, 0) + name('alpha') + struct.pack('>HH', 1, 1), (h, 5353))
    d, a = s.recvfrom(1000); print(h, a)

EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd ipv6 listen [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i ::1 >out.txt 2>err.txt & S=$!; for i in $(seq 100); do ss -lun | grep -q '\]:5353' && break; sleep 0.05; done
python3 - <<'EOP'
exec(open('q.py').read())

import socket, struct
s = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM); s.settimeout(2)
s.sendto(struct.pack('>HHHHHH', 1, 0x100, 1, 0, 0, 0) + name('alpha') + struct.pack('>HH', 1, 1), ('::1', 5353))
d, a = s.recvfrom(1000); print(d.hex(), a[:2][1])

EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd bad listen address [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -i not.an.address 2>&1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd address in use [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1 2>&1 | sed -E 's/[0-9]+ //'; echo rc=${PIPESTATUS[0]}
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd -d daemonizes [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -d -c dnsd.conf -p 5353 -i 127.0.0.1; echo rc=$?; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
print(query('alpha'))
EOP
kill $(ss -lunp | sed -n 's/.*pid=\([0-9]*\).*/\1/p' | head -1)
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd SIGTERM [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
kill -TERM $S; wait $S; echo rc=$?
cat out.txt
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd bad option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -z 2>&1 | head -3; echo rc=${PIPESTATUS[0]}
EOF_INNER
unshare -rn bash t_inner.sh
## dnsd many queries [timeout=20]
cat > dnsd.conf <<'EOF_dnsd_conf'
alpha 1.2.3.4
beta.example 1.2.3.5
EOF_dnsd_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > q.py <<'EOP'
import socket, sys, struct, time
def name(n):
    out = b''
    for l in n.split('.'):
        if l == '' and n == '': continue
        out += bytes([len(l)]) + l.encode()
    return out + b'\0'
def query(n, ty=1, cls=1, flags=0x0100, qd=1, ident=0x1234, raw=None, extra=b'', port=5353, host='127.0.0.1', wait=1.0):
    pkt = raw if raw is not None else struct.pack('>HHHHHH', ident, flags, qd, 0, 0, 0) + name(n) + struct.pack('>HH', ty, cls) + extra
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(wait)
    s.sendto(pkt, (host, port))
    try: d, a = s.recvfrom(2048)
    except socket.timeout: return 'no reply'
    return d.hex()
def ptr(ip): return '.'.join(reversed(ip.split('.'))) + '.in-addr.arpa'
EOP
bb dnsd -c dnsd.conf -p 5353 -i 127.0.0.1  >out.txt 2>err.txt & S=$!; waitudp 5353
python3 - <<'EOP'
exec(open('q.py').read())
for i in range(40): query('alpha', ident=i, wait=0.3)
print(query('alpha'))
EOP
kill $S; wait $S 2>/dev/null; echo srv-rc=$?; cat out.txt; sed -E 's/[0-9]+ //' err.txt
EOF_INNER
unshare -rn bash t_inner.sh
