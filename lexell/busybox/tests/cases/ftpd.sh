## ftpd greeting and quit [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd noop type stru mode allo [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
for c in ['NOOP', 'TYPE I', 'TYPE A', 'STRU F', 'MODE S', 'ALLO 100', 'noop', 'Noop x']: f.cmd(c)
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd syst feat help stat [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
for c in ['SYST', 'FEAT', 'HELP', 'STAT']: f.cmd(c)
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd pwd [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('PWD'); f.cmd('XPWD'); f.cmd('pwd')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd cwd and cdup [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('CWD sub'); f.cmd('PWD'); f.cmd('CWD deeper'); f.cmd('PWD'); f.cmd('CDUP'); f.cmd('PWD'); f.cmd('CDUP'); f.cmd('CDUP'); f.cmd('CDUP'); f.cmd('PWD')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd cwd errors [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('CWD nosuch'); f.cmd('CWD'); f.cmd('CWD a.txt'); f.cmd('CWD ' + 'x' * 300)
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd pwd with a quote in the name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('MKD q"uote'); f.cmd('CWD q"uote'); f.cmd('PWD')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd unknown commands [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
for c in ['FOO', 'XYZZY bar', '', ' ', 'ACCT x', 'SITE help', 'OPTS UTF8 ON', 'ABOR', 'MLSD', 'RNFR x', 'STOR x', 'MKD x', 'DELE x']: f.cmd(c)
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd only the last four letters of a command count [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('XXNOOP'); f.cmd('XPWDX'); f.cmd('ABCDEFGHNOOP'); f.cmd('N\x00OP')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd command case and bit 5 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('nOoP'); f.cmd('N@@P'); f.cmd('Noop')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd user and pass are accepted with -A [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER anybody'); f.cmd('PASS x'); f.cmd('USER'); f.cmd('PASS')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd arguments with several spaces [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('CWD  sub'); f.cmd('PWD')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd space in a file name [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('CWD sp ace'); f.cmd('PWD'); f.cmd('SIZE f g.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd command without a final newline at EOF [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.send(b'NOOP')
f.s.shutdown(socket.SHUT_WR)
f.show(f.resp())
print(f.line())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd bare LF does not end a command [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.send(b'NOOP\n')
time.sleep(0.3)
f.send(b'\r\n')
f.show(f.resp())
f.cmd('NOOP')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd pipelined commands [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.send(b'NOOP\r\nPWD\r\nSYST\r\nNOOP\r\n')
for i in range(4): f.show(f.resp())
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd split command [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
for c in [b'NO', b'O', b'P\r', b'\n']:
    f.send(c); time.sleep(0.1)
f.show(f.resp())
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd long command [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.show(f.raw(b'NOOP ' + b'a' * 20000 + b'\r\n'))
f.cmd('NOOP')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd telnet escapes in commands [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.send(b'N\xff\xffOOP\r\n'); f.show(f.resp())
f.send(b'NO\xff\xf4OP\r\n'); f.show(f.resp())
f.send(b'\xff\xf4\xff\xf2NOOP\r\n'); f.show(f.resp())
f.cmd('CWD sub\xff\xff')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd NUL in a command becomes a newline [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.send(b'MKD a\x00b\r\n'); f.show(f.resp())
f.cmd('CWD a\x00b'); f.cmd('PWD')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stdin that is not a socket shows the usage [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
bb ftpd </dev/null 2>&1 | head -5; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd bad option [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
bb ftpd -z 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd -t bad number [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
bb ftpd -t x 2>&1 | head -3; echo rc=$?
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd retr without port or pasv [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('RETR a.txt'); f.cmd('LIST'); f.cmd('NLST'); f.cmd('STOR x')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd pasv [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('PASV')
f.cmd('EPSV')
f.cmd('PASV')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd retr passive [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('RETR a.txt')
f.get('RETR big.txt')
f.get('RETR zero.bin')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd retr epsv [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('RETR a.txt', ep=True)
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd retr active [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('RETR a.txt', active=True)
f.get('RETR big.txt', active=True)
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd retr errors [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
d = f.pasv(); f.cmd('RETR nosuch'); d.close()
d = f.pasv(); f.cmd('RETR sub'); d.close()
d = f.pasv(); f.cmd('RETR'); d.close()
d = f.pasv(); f.cmd('RETR link')
f.show(f.resp()); d.close()
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd retr follows symlinks [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('RETR link')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd rest and retr [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('REST 3')
f.get('RETR a.txt')
f.get('RETR a.txt')
f.cmd('REST 0')
f.get('RETR a.txt')
f.cmd('REST 100')
f.get('RETR a.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd rest without an argument [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('REST 2'); f.cmd('REST'); f.get('RETR a.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd rest bad number [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('REST abc')
f.show(f.resp())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd rest is cleared by the next transfer even when it fails [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('REST 2')
d = f.pasv(); f.cmd('RETR nosuch'); d.close()
f.get('RETR a.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd port errors [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
for c in ['PORT', 'PORT 1', 'PORT 1,2', 'PORT 1,2,3,4,5,300', 'PORT 1,2,3,4,300,5', 'PORT 1,2,3,4,x,5', 'PORT 1,2,3,4,5,', 'PORT ,1,2', 'PORT 127,0,0,1,0,80', 'PORT 127,0,0,1,1,2junk', 'PORT 1,2,3,4,5,-1']: f.cmd(c)
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd port to a closed port [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('PORT 127,0,0,1,0,9')
f.send(b'RETR a.txt\r\n')
f.show(f.resp())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd size and mdtm [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
for c in ['SIZE a.txt', 'SIZE big.txt', 'SIZE zero.bin', 'MDTM a.txt', 'SIZE sub', 'MDTM sub', 'SIZE nosuch', 'SIZE', 'MDTM', 'SIZE link']: f.cmd(c)
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd list [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('LIST')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd list active [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('LIST', active=True)
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd list with a directory [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('LIST sub')
f.get('LIST sub/deeper')
f.get('LIST nosuch')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd list with options [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('LIST -l')
f.get('LIST -la')
f.get('LIST -aL sub')
f.get('LIST -l sub')
f.get('LIST -')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd list of a file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('LIST a.txt')
f.get('LIST link')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd nlst [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('NLST')
f.get('NLST sub')
f.get('NLST a.txt')
f.get('NLST -l')
f.get('NLST nosuch')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd directories are listed first [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('NLST')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stat with a file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('STAT a.txt'); f.cmd('STAT sub'); f.cmd('STAT nosuch'); f.cmd('STAT -l sub')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd list shows hidden files except . and .. [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
touch .hidden
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('NLST')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd list of an empty directory [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('LIST empty')
f.get('NLST empty')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd list names with unusual characters [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
touch 'we"ird' 'caf\303\251'
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('NLST')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd list closes data connection even when ls is empty [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.get('NLST empty')
f.cmd('NOOP')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd data connection from pasv times out waiting [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -t 2 .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('PASV')
f.send(b'RETR a.txt\r\n')
f.show(f.resp())
print(f.line())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stor [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.put('STOR up.txt', b'uploaded\n')
f.get('RETR up.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stor active [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.put('STOR up.txt', b'uploaded\n', active=True)
f.get('RETR up.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stor overwrites [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.put('STOR a.txt', b'new\n')
f.get('RETR a.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stor big [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.put('STOR big2.txt', b'x' * 3000000)
f.cmd('SIZE big2.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stor errors [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.put('STOR nosuchdir/x', b'x')
f.put('STOR', b'x')
f.put('STOR sub', b'x')
f.cmd('NOOP')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stor without port [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('STOR x')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd appe [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.put('APPE a.txt', b'more\n')
f.put('APPE new.txt', b'first\n')
f.get('RETR a.txt')
f.get('RETR new.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd appe ignores rest [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('REST 3')
f.put('APPE a.txt', b'more\n')
f.get('RETR a.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stou [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.put('STOU ignored', b'unique1\n')
f.put('STOU', b'unique2\n')
f.cmd('NOOP')
f.quit()
EOF_P
cat uniq.* | sort
ls | grep -c '^uniq\.'
rm -f uniq.*
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stor with rest [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('REST 2')
f.put('STOR a.txt', b'XY')
f.get('RETR a.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stor with rest beyond the end [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('REST 10')
f.put('STOR a.txt', b'XY')
f.get('RETR a.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd mkd rmd [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('MKD newdir'); f.cmd('MKD newdir'); f.cmd('MKD'); f.cmd('RMD newdir'); f.cmd('RMD newdir'); f.cmd('RMD sub'); f.cmd('RMD'); f.cmd('MKD a/b/c')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd dele [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('DELE a.txt'); f.cmd('DELE a.txt'); f.cmd('DELE sub'); f.cmd('DELE'); f.cmd('SIZE a.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd rename [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('RNFR a.txt'); f.cmd('RNTO b.txt'); f.cmd('SIZE b.txt'); f.cmd('SIZE a.txt')
f.cmd('RNTO c.txt'); f.cmd('RNFR nosuch'); f.cmd('RNTO d.txt'); f.cmd('RNTO e'); f.cmd('RNFR'); f.cmd('RNTO')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd write commands need -w [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
for c in ['MKD d', 'RMD sub', 'DELE a.txt', 'RNFR a.txt', 'RNTO b', 'STOR x', 'APPE x', 'STOU']: f.cmd(c)
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stor in a deep directory [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -w .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('CWD sub/deeper')
f.put('STOR d.txt', b'deep\n')
f.cmd('CDUP')
f.get('NLST deeper')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd chroot directory argument [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A sub
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('PWD'); f.cmd('CDUP'); f.cmd('CDUP'); f.cmd('PWD'); f.cmd('CWD /'); f.cmd('CWD /deeper'); f.cmd('CWD ..'); f.cmd('PWD'); f.cmd('SIZE /s.txt'); f.cmd('SIZE ../a.txt')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd missing directory argument [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A /nonexistent/dir
python3 -  <<'EOF_P'
from fc import *
f = F()
f.show(f.resp())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd directory argument that is a file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A a.txt
python3 -  <<'EOF_P'
from fc import *
f = F()
f.show(f.resp())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd login with a password [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER ftpuser'); f.cmd('PASS secret'); f.cmd('PWD'); f.cmd('NOOP')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd wrong password [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER ftpuser'); f.cmd('PASS wrong'); f.cmd('PWD'); f.cmd('USER ftpuser'); f.cmd('PASS secret'); f.cmd('PWD')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd unknown user [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER nosuchuser'); f.cmd('PASS x'); f.cmd('NOOP')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd commands before login [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv .
python3 -  <<'EOF_P'
from fc import *
f = F()
for c in ['PWD', 'NOOP', 'LIST', 'RETR a.txt', 'SYST', 'PASS x', 'HELP']: f.cmd(c)
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd quit before login [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd pass before user [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('PASS secret'); f.cmd('USER ftpuser'); f.cmd('PASS secret'); f.cmd('NOOP')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd user twice [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER nosuchuser'); f.cmd('USER ftpuser'); f.cmd('PASS secret'); f.cmd('NOOP')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd password in the passwd file [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER plain'); f.cmd('PASS plainpw'); f.cmd('NOOP')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd empty password field in shadow [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER nopass'); f.cmd('PASS'); f.cmd('NOOP')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd locked account [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER locked'); f.cmd('PASS anything'); f.cmd('PASS'); f.cmd('NOOP')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd root with a starred shadow password [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER root'); f.cmd('PASS root'); f.cmd('NOOP')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd anonymous login with -a [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv -a anon .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER anonymous'); f.cmd('PWD'); f.cmd('SYST')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd anonymous without -a asks for a password [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER anonymous'); f.cmd('PASS x'); f.cmd('NOOP')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd -a with another user [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv -a anon .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER ftpuser'); f.cmd('PASS secret'); f.cmd('NOOP')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd -a with an unknown anonymous user [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv -a nosuch .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER anonymous'); f.cmd('PASS x'); f.cmd('NOOP')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd user home is not used for the chroot [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv sub
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER ftpuser'); f.cmd('PASS secret'); f.cmd('PWD'); f.cmd('SIZE s.txt')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd -A ignores logins [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
cd ..
cp /etc/passwd pw.orig 2>/dev/null
cat > passwd <<'E'
root:x:0:0:root:/:/bin/sh
ftpuser:x:0:0:ftp user:SRVDIR:/bin/sh
nopass:x:0:0:no password:SRVDIR:/bin/sh
locked:*:0:0:locked:SRVDIR:/bin/sh
plain:HASH_PLAIN:0:0:plain in passwd:SRVDIR:/bin/sh
anon:x:0:0:anonymous:SRVDIR/sub:/bin/sh
E
cat > shadow <<'E'
root:*:19000::::::
ftpuser:HASH_FTP:19000:0:99999:7:::
nopass::19000:0:99999:7:::
locked:!:19000:0:99999:7:::
E
HFTP=$(python3 -c "import crypt; print(crypt.crypt('secret', '\$1\$saltsalt\$'))" 2>/dev/null || openssl passwd -1 -salt saltsalt secret)
HPLAIN=$(openssl passwd -1 -salt abcdefgh plainpw)
sed -i "s#SRVDIR#$PWD/srv#; s#HASH_PLAIN#$HPLAIN#" passwd
sed -i "s#HASH_FTP#$HFTP#" shadow
if [ -z "$IN_MNT" ]; then exec env IN_MNT=1 unshare -m bash "$0" "$@"; fi
mount --bind passwd /etc/passwd && mount --bind shadow /etc/shadow || echo "mount failed"
cd srv
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('USER nosuch'); f.cmd('PASS x'); f.cmd('PWD')
f.quit()
EOF_P
stop
rm -f ../passwd ../shadow ../pw.orig
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd -v logs errors [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -v .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('RETR a.txt'); f.cmd('CWD nosuch'); f.cmd('FOO')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd -vv logs everything [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -vv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('PWD'); f.cmd('CWD nosuch'); f.cmd('FEAT'); f.get('LIST sub')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd -vv with telnet bytes [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -vv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.send(b'N\xff\xffOOP\r\n'); f.show(f.resp())
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd -S [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -S .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('CWD nosuch')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd -Sv [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -Sv .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('CWD nosuch')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd -S twice acts as -v level 2 [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -SS .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('CWD nosuch')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd -v transfer errors [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl | sed -E 's/write error: (Broken pipe|Connection reset by peer)/write error: PIPE_OR_RESET/'; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
head -c 30000000 /dev/zero > big.bin
srv -A -v .
python3 -  <<'EOF_P'
from fc import *
f = F()
d = f.pasv()
f.send(b'RETR big.bin\r\n')
f.show(f.resp())
d.close()
time.sleep(0.5)
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd idle timeout [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -t 2 .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.cmd('NOOP')
time.sleep(3.5)
f.show(f.resp())
print(f.line())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd absolute timeout [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -t 10 -T 3 .
python3 -  <<'EOF_P'
from fc import *
f = F()
for i in range(5):
    f.cmd('NOOP'); time.sleep(1)
f.show(f.resp())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd -t 0 never times out [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -t 0 -T 0 .
python3 -  <<'EOF_P'
from fc import *
f = F()
time.sleep(2.5)
f.cmd('NOOP')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd timeout is cut to the absolute timeout [timeout=30]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -t 100 -T 2 .
python3 -  <<'EOF_P'
from fc import *
f = F()
time.sleep(3.5)
f.show(f.resp())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd stalled transfer times out [timeout=40]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
head -c 30000000 /dev/zero > big.bin
srv -A -t 2 .
python3 -  <<'EOF_P'
from fc import *
f = F()
d = f.pasv()
f.send(b'RETR big.bin\r\n')
f.show(f.resp())
time.sleep(6)
r = f.resp()
f.show([x for x in r if x is None or x.startswith(b'421')])
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd slow transfer does not time out [timeout=60]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
head -c 8000000 /dev/zero > big.bin
srv -A -t 2 .
python3 -  <<'EOF_P'
from fc import *
f = F()
d = f.pasv()
f.send(b'RETR big.bin\r\n')
f.show(f.resp())
n = 0
while True:
    time.sleep(0.25)
    x = d.recv(1000000)
    if not x: break
    n += len(x)
print(n)
f.show(f.resp())
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd client closes the control connection [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A -v .
python3 -  <<'EOF_P'
from fc import *
f = F()
f.s.close()
time.sleep(0.3)
f = F()
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd client closes during a transfer [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl | sed -E 's/write error: (Broken pipe|Connection reset by peer)/write error: PIPE_OR_RESET/'; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
head -c 30000000 /dev/zero > big.bin
srv -A -v .
python3 -  <<'EOF_P'
from fc import *
f = F()
d = f.pasv()
f.send(b'RETR big.bin\r\n')
f.show(f.resp())
d.close()
f.s.close()
time.sleep(0.5)
f = F()
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd several sessions at once [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
a = F(); b = F()
a.cmd('CWD sub'); b.cmd('PWD'); a.cmd('PWD')
a.quit(); b.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
## ftpd pasv ports are released [timeout=20]
cat > t_inner.sh <<'EOF_INNER'
export PYTHONDONTWRITEBYTECODE=1
trap 'kill $(jobs -p) 2>/dev/null' EXIT
bb() { local a="$1"; shift; "$BB_LINKS/$a" "$@"; }
ip link set lo up
waitfor() { for i in $(seq 200); do [ -e "$1" ] && return 0; sleep 0.05; done; echo "TIMEOUT waiting for $1"; return 1; }
waitport() { for i in $(seq 200); do (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null && return 0; sleep 0.05; done; echo "TIMEOUT waiting for port $1"; return 1; }
waitlisten() { for i in $(seq 200); do ss -ltn 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT listen $1"; return 1; }
waitudp() { for i in $(seq 200); do ss -lun 2>/dev/null | grep -q ":$1 " && return 0; sleep 0.05; done; echo "TIMEOUT udp $1"; return 1; }
norm() { sed -E 's/:[0-9]{5}\b/:PORT/g; s/:[0-9]{5}\)/:PORT)/g'; }
norm_t() { sed -E 's/completed in [0-9]+ms/completed in Nms/'; }
cat > fc.py <<'EOF_FC'

import socket, sys, re, time, hashlib
def esc(b): return b.decode('latin1').encode('unicode_escape').decode('ascii')
def norm(l):
    l = re.sub(r'\((\d+,\d+,\d+,\d+),\d+,\d+\)', r'(\1,P,P)', l)
    l = re.sub(r'\|\|\|\d+\|', '|||P|', l)
    l = re.sub(r'uniq\.[A-Za-z0-9]{6}', 'uniq.XXXXXX', l)
    return l
class F:
    def __init__(s, port=2121, wait=True):
        s.s = socket.create_connection(('127.0.0.1', port)); s.s.settimeout(float(sys.argv[1]) if len(sys.argv) > 1 else 10)
        s.buf = b''
        s.dsock = None
        if wait: s.show(s.resp())
    def line(s):
        while b'\n' not in s.buf:
            try: d = s.s.recv(65536)
            except socket.timeout: return None
            except ConnectionError: d = b''
            if not d:
                if s.buf: l, s.buf = s.buf, b''; return l
                return None
            s.buf += d
        l, s.buf = s.buf.split(b'\n', 1)
        return l + b'\n'
    def resp(s):
        out = []
        while True:
            l = s.line()
            if l is None: out.append(None); return out
            out.append(l)
            if re.match(rb'^\d{3} ', l) and not (len(out) > 1 and re.match(rb'^\d{3}-', out[0]) and out[0][:3] != l[:3]): return out
            if not re.match(rb'^\d{3}-', out[0]) and re.match(rb'^\d{3} ', l): return out
    def show(s, r):
        for l in r:
            print('<closed>' if l is None else norm(esc(l)))
    def send(s, b):
        if isinstance(b, str): b = b.encode('latin1')
        s.s.sendall(b)
    def cmd(s, line, quiet=False):
        s.send(line if isinstance(line, bytes) else line.encode('latin1'))
        s.send(b'\r\n')
        r = s.resp()
        if not quiet: s.show(r)
        return r
    def raw(s, data):
        s.send(data)
        r = s.resp(); s.show(r); return r
    def pasv(s, ep=False):
        r = s.cmd('EPSV' if ep else 'PASV')
        l = r[0].decode()
        if ep:
            port = int(re.search(r'\|\|\|(\d+)\|', l).group(1))
        else:
            m = re.search(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)', l)
            port = int(m.group(5)) * 256 + int(m.group(6))
        d = socket.create_connection(('127.0.0.1', port)); d.settimeout(8)
        return d
    def port(s):
        l = socket.socket(); l.bind(('127.0.0.1', 0)); l.listen(1); l.settimeout(8)
        p = l.getsockname()[1]
        s.cmd('PORT 127,0,0,1,%d,%d' % (p >> 8, p & 255))
        return l
    def recvall(s, d, n=None):
        b = b''
        try:
            while True:
                x = d.recv(65536)
                if not x: break
                b += x
        except socket.timeout: b += b'<timeout>'
        d.close()
        return b
    def get(s, line, ep=False, active=False, show_data=True):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        data = s.recvall(d)
        r2 = s.resp(); s.show(r2)
        if show_data:
            if len(data) < 300 or b'\x00' in data[:100]: print('data:', esc(data))
            else: print('data: %d bytes md5 %s' % (len(data), hashlib.md5(data).hexdigest()))
        return data
    def put(s, line, data, ep=False, active=False):
        if active:
            l = s.port(); s.send(line + '\r\n'); d, _ = l.accept(); l.close()
        else:
            d = s.pasv(ep); s.send(line + '\r\n')
        r1 = s.resp(); s.show(r1)
        if r1[0] and r1[0][:3] in (b'150',):
            d.sendall(data); d.close()
            r2 = s.resp(); s.show(r2)
        else:
            d.close()
    def quit(s):
        s.cmd('QUIT')
        s.s.close()
EOF_FC
export PYTHONPATH=$PWD
en() { sed -E 's/[0-9]+/N/g'; }
enl() { sed -E 's/\(([0-9]+,){5}[0-9]+\)/(PASV)/; s/\[[0-9]+\]/[N]/g; s/uniq\.[A-Za-z0-9]{6}/uniq.XXXXXX/g'; }
srv() { bb tcpsvd -c 5 127.0.0.1 2121 $BB_LINKS/ftpd "$@" 2>err.txt & SP=$!; waitlisten 2121; }
stop() { kill -TERM $SP 2>/dev/null; { wait $SP; } 2>/dev/null; sleep 0.1; grep -v -E '^tcpsvd' err.txt | enl; rm -f err.txt; }
site() {
  rm -rf srv; mkdir -p srv/sub srv/sub/deeper srv/empty "srv/sp ace"
  printf 'hello\n' > srv/a.txt
  seq 1 20000 > srv/big.txt
  printf 'in sub\n' > srv/sub/s.txt
  printf 'x\n' > "srv/sp ace/f g.txt"
  : > srv/zero.bin
  ln -s a.txt srv/link
  find srv -exec touch -h -d '2020-01-02 03:04:05 UTC' {} +
  cd srv
}
site
srv -A .
python3 -  <<'EOF_P'
from fc import *
f = F()
for i in range(5): f.cmd('PASV')
f.get('NLST')
f.quit()
EOF_P
stop
EOF_INNER
unshare -rn bash t_inner.sh
