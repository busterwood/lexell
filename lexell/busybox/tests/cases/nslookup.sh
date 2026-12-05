## nslookup A and AAAA default lookup [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    if qt == 1: return [reply(p, [rr(name, 1, A('1.2.3.4')), rr(name, 1, A('5.6.7.8'))])]
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup example.com 127.0.0.1; echo rc=$?; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup answers with AAAA [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    if qt == 28: return [reply(p, [rr(name, 28, AAAA('2001:db8::1'))])]
    if qt == 1: return [reply(p, [rr(name, 1, A('10.0.0.1'))])]
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup authoritative answer [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    if qt == 1: return [reply(p, [rr(name, 1, A('1.2.3.4'))], aa=1)]
    return [reply(p, aa=1)]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -debug prints query timing [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    if qt == 1: return [reply(p, [rr(name, 1, A('1.2.3.4')), rr(name, 1, A('5.6.7.8'))])]
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -debug example.com 127.0.0.1 | norm_t; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -debug authoritative [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('1.2.3.4'))] if qt == 1 else [], aa=1)]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -debug example.com 127.0.0.1 | norm_t
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -type=mx [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 15, struct.pack('>H', 10) + enc('mail.example.com'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=mx example.com 127.0.0.1; echo rc=$?; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -type=ns [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 2, enc('ns1.example.com')), rr(name, 2, enc('ns2.example.com'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=ns example.com 127.0.0.1; echo rc=$?; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -type=cname [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 5, enc('real.example.com'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=cname example.com 127.0.0.1; echo rc=$?; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -type=txt [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 16, b'\x0bhello world')])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=txt example.com 127.0.0.1; echo rc=$?; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -type=srv [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 33, struct.pack('>HHH', 1, 2, 8080) + enc('target.example.com'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=srv example.com 127.0.0.1; echo rc=$?; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -type=a [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('9.9.9.9'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com 127.0.0.1; echo rc=$?; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -type=aaaa [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 28, AAAA('::1'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=aaaa example.com 127.0.0.1; echo rc=$?; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -type=soa [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 6, enc('ns.example.com') + enc('admin.example.com') + struct.pack('>IIIII', 2024010101, 7200, 3600, 1209600, 300))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=soa example.com 127.0.0.1; echo rc=$?; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -type=any [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('1.1.1.1')), rr(name, 2, enc('ns.example.com')), rr(name, 15, struct.pack('>H', 5) + enc('mx.example.com'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=any example.com 127.0.0.1; echo rc=$?; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -type uppercase [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 15, struct.pack('>H', 10) + enc('mail.example.com'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=MX example.com 127.0.0.1
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -querytype and abbreviations [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 2, enc('ns1.example.com'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -querytype=ns example.com 127.0.0.1; bb nslookup -ty=ns example.com 127.0.0.1; bb nslookup -q=ns example.com 127.0.0.1; bb nslookup -qu=ns example.com 127.0.0.1
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup several -type options [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    if qt == 1: return [reply(p, [rr(name, 1, A('1.2.3.4'))])]
    if qt == 2: return [reply(p, [rr(name, 2, enc('ns1.example.com'))])]
    return [reply(p, [rr(name, 15, struct.pack('>H', 10) + enc('mail.example.com'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=ns -type=mx -type=a example.com 127.0.0.1; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup PTR lookup of an address [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 12, enc('host.example.com'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup 1.2.3.4 127.0.0.1; echo rc=$?; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup PTR lookup of an IPv6 address [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 12, enc('host6.example.com'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup 2001:db8::1 127.0.0.1; echo rc=$?; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup v4-mapped IPv6 address is an IPv4 PTR [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 12, enc('mapped.example.com'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup ::ffff:1.2.3.4 127.0.0.1; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup numeric strings that are not addresses are names [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup 1.2.3 127.0.0.1; bb nslookup 01.2.3.4 127.0.0.1; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup NXDOMAIN [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, rcode=3)]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup nonexistent.example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup REFUSED and NOTIMP [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, rcode=5 if qt == 1 else 4)]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com 127.0.0.1; echo rc=$?; bb nslookup -type=ns example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup SERVFAIL is retried then reported [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, rcode=2)]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com 127.0.0.1; echo rc=$?; wc -l < q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup SERVFAIL then success [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    import os
    n = len(open('q.log').read().splitlines())
    if n < 2: return [reply(p, rcode=2)]
    return [reply(p, [rr(name, 1, A('4.4.4.4'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com 127.0.0.1; echo rc=$?; wc -l < q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup unknown rcodes [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, rcode=9 if qt == 1 else 13)]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com 127.0.0.1; bb nslookup -type=ns example.com 127.0.0.1
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup parse error: truncated record [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    r = reply(p, [rr(name, 1, A('1.2.3.4'))])
    return [r[:-2]]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup parse error: bad A record length [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, b'\x01\x02\x03')])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup parse error: bad AAAA record length [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 28, b'\x01\x02\x03')])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=aaaa example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup MX record too short [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 15, b'\x00')])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=mx example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup TXT record too short and empty [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 16, b'')])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=txt example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup TXT string longer than record [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 16, b'\x09short')])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=txt example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup TXT with zero length string and with several strings [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 16, b'\x00'), rr(name, 16, b'\x03abc\x03def'), rr(name, 16, b'\x05ab\x00cd')])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=txt example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup SRV and SOA records too short [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 33 if qt == 33 else 6, b'\x00\x01\x00\x02')])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=srv example.com 127.0.0.1; bb nslookup -type=soa example.com 127.0.0.1
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup SOA with truncated numbers [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 6, enc('ns.x') + enc('a.x') + b'\x00' * 19)])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=soa example.com 127.0.0.1
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup unknown record types are skipped [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 99, b'abc'), rr(name, 1, A('3.3.3.3'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=any example.com 127.0.0.1
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup compressed names [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    q = parseq(p)[3]
    ans = struct.pack('>H', 0xc00c) + struct.pack('>HHIH', 2, 1, 60, 8) + b'\x03ns1' + b'\xc0\x10' 
    # rdata: "ns1" + pointer to offset 16 ("example.com" starts after the first label: 12 + 1 + 7 = after "example" label)
    r = reply(p, [])
    r = r[:6] + struct.pack('>H', 1) + r[8:] + ans
    return [r]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=ns example.com 127.0.0.1
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup name pointer loop is a parse error [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    r = reply(p, [])
    r = r[:6] + struct.pack('>H', 1) + r[8:] + b'\xc0\x0c' + struct.pack('>HHIH', 2, 1, 60, 2) + b'\xc0\x00'
    return [r]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=ns example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup names with special characters are escaped [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    labels = b'\x07a.b c\"d' + b'\x03com\x00'
    return [reply(p, [rr(name, 2, labels), rr(b'\x04te;t\x03com\x00', 2, enc('x.com'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=ns example.com 127.0.0.1
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup reply with wrong id is ignored, then the right one counts [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('6.6.6.6'))], id_=(parseq(p)[0] ^ 0x5555) & 0xffff), reply(p, [rr(name, 1, A('1.2.3.4'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup duplicate replies are dropped [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    r = reply(p, [rr(name, 1, A('1.2.3.4'))])
    return [r, r]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup tiny packets are ignored [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [b'ab']
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -retry=1 -timeout=1 -type=a example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup no answer at all times out [timeout=30]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return []
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -retry=1 -timeout=1 example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup answers for only one of two queries [timeout=30]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    if qt == 1: return [reply(p, [rr(name, 1, A('1.2.3.4'))])]
    return []
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -retry=1 -timeout=1 example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup server not listening: read errors then timeout [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nslookup -retry=1 -timeout=1 example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -port [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    if qt == 1: return [reply(p, [rr(name, 1, A('1.2.3.4')), rr(name, 1, A('5.6.7.8'))])]
    return [reply(p)]
serve(5353, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.5353
bb nslookup -port=5353 example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -port with server:port address given as host [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    if qt == 1: return [reply(p, [rr(name, 1, A('1.2.3.4')), rr(name, 1, A('5.6.7.8'))])]
    return [reply(p)]
serve(5353, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.5353
bb nslookup example.com 127.0.0.1:5353; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -port invalid [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nslookup -port=0 example.com 127.0.0.1; echo rc=$?; bb nslookup -port=70000 example.com 127.0.0.1; echo rc=$?; bb nslookup -port=x example.com 127.0.0.1; echo rc=$?; bb nslookup -port example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -retry and -timeout invalid [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nslookup -retry=0 example.com 127.0.0.1; echo rc=$?; bb nslookup -timeout=0 example.com 127.0.0.1; echo rc=$?; bb nslookup -t=x example.com 127.0.0.1; echo rc=$?; bb nslookup -retry=x example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -t is timeout [timeout=30]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return []
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -t=1 -retry=1 example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup -timeout long form [timeout=30]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return []
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -timeout=1 -retry=1 -type=a example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup invalid query type [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nslookup -type=bogus example.com 127.0.0.1; echo rc=$?; bb nslookup -type= example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup unknown option is usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nslookup -bogus example.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup ambiguous option abbreviation is usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nslookup -t example.com 127.0.0.1 >/dev/null 2>&1; bb nslookup -r= example.com 127.0.0.1 >/dev/null 2>&1; echo rc=$?; bb nslookup -ty -qu x 2>&1 | head -3
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup no arguments is usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nslookup; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup only options is usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nslookup -debug -type=a; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup three operands is usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nslookup a b c; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup --help [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nslookup --help; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup bad server name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
bb nslookup example.com 'no such host'; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup server by hostname [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('1.2.3.4'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com localhost; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup server from resolv.conf [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('1.2.3.4'))])]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver 127.0.0.1
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup resolv.conf with spaces and comments [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('1.2.3.4'))])]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
# comment

   
nameserver 127.0.0.1
search
foo
nameserver
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup resolv.conf nameserver with extra spaces keeps them [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('1.2.3.4'))])]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver   127.0.0.1
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup first resolv.conf server fails, the second answers [timeout=30]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('1.2.3.4'))])]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver 127.0.0.2
nameserver 127.0.0.1
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup -retry=1 -timeout=1 -type=a example.com; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup no nameserver in resolv.conf falls back to 127.0.0.1 [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('1.2.3.4'))])]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
search example.org
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup empty resolv.conf [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('1.2.3.4'))])]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'

EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com; echo rc=$?
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup search list adds suffixes to short names [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('1.2.3.4'))])]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver 127.0.0.1
search foo.com bar.org
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a host; echo rc=$?; cat q.log
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup search with A and AAAA [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('1.2.3.4'))] if qt == 1 else [])]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver 127.0.0.1
search foo.com
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup host; cat q.log
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup domain directive and search override [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver 127.0.0.1
domain a.com
search b.org
domain c.net
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a host; cat q.log
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup domain after search is ignored [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver 127.0.0.1
search b.org
domain c.net
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a host; cat q.log
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup names with a dot get no search suffix [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver 127.0.0.1
search foo.com
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a host.sub; cat q.log
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup PTR gets no search suffix [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver 127.0.0.1
search foo.com
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=ptr host; bb nslookup 1.2.3.4; cat q.log
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup domain . means no search [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver 127.0.0.1
domain .
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a host; cat q.log
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup trailing dot name [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr(name, 1, A('1.2.3.4'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=a example.com. 127.0.0.1; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup name with a label over 63 characters [timeout=30]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return []
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -retry=1 -timeout=1 -type=a xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx.com 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup name with an empty label [timeout=30]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return []
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -retry=1 -timeout=1 -type=a a..b 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup name that is a dot [timeout=30]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -retry=1 -timeout=1 -type=a . 127.0.0.1; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup trust-ad option sets the AD bit [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver 127.0.0.1
options ndots:1 trust-ad
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup example.com 127.0.0.1 >/dev/null; cat q.log
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup options line without trust-ad leaves AD clear [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver 127.0.0.1
options edns0
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
bb nslookup example.com 127.0.0.1 >/dev/null; cat q.log
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup RES_OPTIONS trust-ad sets the AD bit [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > resolv.conf <<'EOF_resolv_conf'
nameserver 127.0.0.1
EOF_resolv_conf
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
mount --bind resolv.conf /etc/resolv.conf
python3 dns.srv.py & waitfor ready.53
RES_OPTIONS=trust-ad bb nslookup example.com 127.0.0.1 >/dev/null; cat q.log
EOF_INNER
unshare -rnm bash t_inner.sh
## nslookup query flags and names are logged [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p)]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup example.com 127.0.0.1 >/dev/null; cat q.log
EOF_INNER
unshare -rn bash t_inner.sh
## nslookup answers with a short name root [timeout=20]
cat > dns.py <<'EOF_dns_py'
import socket, struct, sys, time, signal
signal.alarm(25)
def enc(n):
    if n in ('', '.'): return b'\0'
    out = b''
    for l in n.rstrip('.').split('.'):
        out += bytes([len(l)]) + l.encode('latin1')
    return out + b'\0'
def rr(name, ty, rdata, ttl=60, cls=1):
    return (name if isinstance(name, bytes) else enc(name)) + struct.pack('>HHIH', ty, cls, ttl, len(rdata)) + rdata
def parseq(p):
    id_, fl, qd, an, ns, ar = struct.unpack('>HHHHHH', p[:12])
    i = 12; labels = []
    while p[i]:
        labels.append(p[i+1:i+1+p[i]].decode('latin1')); i += p[i] + 1
    qtype, qclass = struct.unpack('>HH', p[i+1:i+5])
    return id_, '.'.join(labels), qtype, p[12:i+5]
def reply(p, answers=(), rcode=0, aa=0, authority=(), additional=(), flags_extra=0, id_=None):
    id_q, name, qt, qsec = parseq(p)
    fl = 0x8000 | 0x0100 | 0x0080 | (aa << 10) | rcode | flags_extra
    return struct.pack('>HHHHHH', id_q if id_ is None else id_, fl, 1, len(answers), len(authority), len(additional)) + qsec + b''.join(answers) + b''.join(authority) + b''.join(additional)
def serve(port, handler, host='127.0.0.1', log='q.log'):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, port))
    open('ready.%d' % port, 'w').close()
    lg = open(log, 'a', buffering=1)
    while True:
        p, a = s.recvfrom(1024)
        id_, name, qt, _ = parseq(p)
        lg.write('%s %d flags=%02x%02x\n' % (name, qt, p[2], p[3]))
        for r in handler(p, name, qt):
            s.sendto(r, a)
A = lambda ip: bytes(int(x) for x in ip.split('.'))
AAAA = lambda ip: socket.inet_pton(socket.AF_INET6, ip)
EOF_dns_py
cat > dns.srv.py <<'EOF_dns_srv_py'
from dns import *
def handler(p, name, qt):
    return [reply(p, [rr('.', 2, enc('a.root-servers.net'))])]
serve(53, handler)
EOF_dns_srv_py
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
python3 dns.srv.py & waitfor ready.53
bb nslookup -type=ns . 127.0.0.1
EOF_INNER
unshare -rn bash t_inner.sh
